#!/usr/bin/env bash
# hedge protocol interoperability matrix
#
# every leg is its own assertion: it starts the hedge binary against a checked-in
# configuration, drives it with a real client, and fails the run if the observed
# result is not the one policy requires. the legs are written down once here so
# the record in README.md is produced rather than transcribed.

set -u

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root" || exit 1

binary="${HEDGE_BINARY:-out/linux-x86_64/debug/bin/hedge}"
fixtures="test/interop/fixtures"
# git keeps no mode bit but the executable one, and hedge refuses a private key
# file group or other can read
chmod 600 "$fixtures"/*.key
work="$(mktemp -d)"
origin_pid=""
# longer than any request may be, and served only while its checks run
long_file="test/interop/public/files/long.bin"
# a file with a compressed sibling that says something else, for the same time
ready_file="test/interop/public/files/ready.txt"
trap 'rm -rf "$work" "$long_file" "$ready_file" "$ready_file.gz"; stop_server; stop_origin' EXIT

stop_origin() {
    if [ -n "$origin_pid" ] && kill -0 "$origin_pid" 2>/dev/null; then
        kill "$origin_pid" 2>/dev/null
        wait "$origin_pid" 2>/dev/null
    fi
    origin_pid=""
}

passed=0
failed=0
server_pid=""

stop_server() {
    if [ -n "$server_pid" ] && kill -0 "$server_pid" 2>/dev/null; then
        kill "$server_pid" 2>/dev/null
        wait "$server_pid" 2>/dev/null
    fi
    server_pid=""
}

start_server() {
    stop_server
    local admin_token="${2-}"
    if [ -n "$admin_token" ]; then
        HEDGE_ADMIN_TOKEN="$admin_token" "$binary" "$1" > "$work/server.log" 2>&1 &
    else
        "$binary" "$1" > "$work/server.log" 2>&1 &
    fi
    server_pid=$!
    for _ in $(seq 50); do
        if grep -q 'hedge: ready' "$work/server.log" 2>/dev/null; then return 0; fi
        if ! kill -0 "$server_pid" 2>/dev/null; then break; fi
        sleep 0.1
    done
    echo "FAILED  server did not become ready for $1"
    cat "$work/server.log"
    return 1
}

check() {
    local name="$1"
    local expected="$2"
    local actual="$3"
    if [ "$expected" = "$actual" ]; then
        echo "pass    $name"
        passed=$((passed + 1))
    else
        echo "FAILED  $name (expected '$expected', got '$actual')"
        failed=$((failed + 1))
    fi
}

curl_code() {
    timeout 30 curl -sS -o /dev/null -w '%{http_code}' "$@" 2>/dev/null
}

# the status of an exchange the client saw through, nothing if it had to give up
curl_whole() {
    local code
    code="$(curl_code --max-time 5 "$@")" && echo "$code"
}

curl_body() {
    timeout 30 curl -sS "$@" 2>/dev/null
}

# --- raw client for the legs no packaged client can express -------------------

raw_exchange() {
    # $1 port, $2 python bytes literal to send, prints the reply as latin-1 text
    timeout 15 python3 - "$1" "$2" <<'PY'
import socket, sys
port = int(sys.argv[1])
payload = sys.argv[2].encode('latin-1').decode('unicode_escape').encode('latin-1')
s = socket.create_connection(('127.0.0.1', port), timeout=10)
s.sendall(payload)
s.settimeout(3)
out = b''
try:
    while True:
        chunk = s.recv(65536)
        if not chunk:
            break
        out += chunk
except (socket.timeout, TimeoutError):
    pass
s.close()
sys.stdout.write(out.decode('latin-1'))
PY
}

alert_of() {
    # the numeric TLS alert an OpenSSL client reports, or "none"
    local out
    out="$(timeout 15 openssl s_client "$@" -quiet </dev/null 2>&1)"
    local number
    number="$(printf '%s' "$out" | sed -n 's/.*SSL alert number \([0-9]*\).*/\1/p' | head -1)"
    if [ -z "$number" ]; then echo "none"; else echo "$number"; fi
}

echo "hedge protocol interoperability"
echo "curl:    $(curl --version | head -1)"
echo "openssl: $(openssl version)"
echo "gnutls:  $(gnutls-cli --version | head -1)"
echo

# --- the main configuration --------------------------------------------------

export PYTHONDONTWRITEBYTECODE=1
python3 test/interop/origin.py 9090 test/interop \
    > "$work/origin.log" 2>&1 &
origin_pid=$!
start_server test/interop/hedge.toml || exit 1

large="test/interop/public/files/large.txt"
head -c 100000 "$large" > "$work/upload.bin"

check "cleartext HTTP/1.1" 200 \
    "$(curl_code --http1.1 -H 'Host: localhost' http://127.0.0.1:9080/hello)"
check "cleartext HTTP/2 prior knowledge" 200 \
    "$(curl_code --http2-prior-knowledge -H 'Host: localhost' http://127.0.0.1:9080/hello)"
check "cleartext HTTP/2 prior knowledge, request body" 200 \
    "$(curl_code --http2-prior-knowledge -H 'Host: localhost' \
        --data-binary @"$work/upload.bin" http://127.0.0.1:9080/echo)"

# every leg above runs one client against an idle server, where an exchange that
# waits 40 ms on a timer instead of 1 ms on readiness still passes. a keep-alive
# HTTP/2 connection that pays the peer's delayed acknowledgement once per
# exchange serves about 22 requests a second, so the rate is the assertion.
h2_keepalive_elapsed_ms() {
    local args=()
    local _
    for _ in $(seq 100); do args+=(http://127.0.0.1:9080/hello -o /dev/null); done
    local started finished codes expected
    started="$(date +%s%N)"
    codes="$(timeout 60 curl -sS --http2-prior-knowledge -H 'Host: localhost' \
        -w '%{http_code}' "${args[@]}" 2>/dev/null)"
    finished="$(date +%s%N)"
    expected="$(printf '200%.0s' $(seq 100))"
    if [ "$codes" != "$expected" ]; then echo "not-served"; return; fi
    echo $(( (finished - started) / 1000000 ))
}

h2_elapsed="$(h2_keepalive_elapsed_ms)"
if [ "$h2_elapsed" != "not-served" ] && [ "$h2_elapsed" -lt 2000 ]; then
    check "one HTTP/2 connection serves 100 requests without waiting on a timer" ok ok
else
    check "one HTTP/2 connection serves 100 requests without waiting on a timer" \
        "under 2000 ms" "$h2_elapsed ms"
fi

check "TLS ALPN selects http/1.1" 200 \
    "$(curl_code --http1.1 --cacert $fixtures/root.pem \
        --resolve api.example.com:9443:127.0.0.1 https://api.example.com:9443/hello)"
check "TLS ALPN selects h2" 200 \
    "$(curl_code --http2 --cacert $fixtures/root.pem \
        --resolve api.example.com:9443:127.0.0.1 https://api.example.com:9443/hello)"
check "TLS h2 request body" 200 \
    "$(curl_code --http2 --cacert $fixtures/root.pem \
        --resolve api.example.com:9443:127.0.0.1 --data-binary @"$work/upload.bin" \
        https://api.example.com:9443/echo)"
check "TLS http/1.1 request body" 200 \
    "$(curl_code --http1.1 --cacert $fixtures/root.pem \
        --resolve api.example.com:9443:127.0.0.1 --data-binary @"$work/upload.bin" \
        https://api.example.com:9443/echo)"

check "cleartext WebSocket to an upstream" ok \
    "$(timeout 30 python3 test/interop/websocket.py 9080 localhost /public/socket 2>&1 | tail -1)"
check "TLS WebSocket to an upstream" ok \
    "$(timeout 30 python3 test/interop/websocket.py 9443 api.example.com /public/socket \
        $fixtures/root.pem 2>&1 | tail -1)"
check "cleartext WebSocket on a stream of HTTP/2" ok \
    "$(timeout 30 python3 test/interop/websocket.py --h2 9080 localhost /public/socket 2>&1 \
        | tail -1)"
check "TLS WebSocket on a stream of HTTP/2" ok \
    "$(timeout 30 python3 test/interop/websocket.py --h2 9443 api.example.com /public/socket \
        $fixtures/root.pem 2>&1 | tail -1)"
check "a WebSocket its upstream is asked for over HTTP/2 is an ordinary request" 426 \
    "$(curl_code --http2 --cacert $fixtures/root.pem \
        --resolve api.example.com:9443:127.0.0.1 https://api.example.com:9443/public/socket)"

check "QUIC TLS ALPN selects h3" 200 \
    "$(curl_code --http3-only --cacert $fixtures/root.pem \
        --resolve api.example.com:9443:127.0.0.1 \
        https://api.example.com:9443/hello)"
# a name that the QUIC listener serves too says so over TLS, and only there
advertised() {
    timeout 30 curl -sS -o /dev/null -D - --cacert $fixtures/root.pem \
        --resolve api.example.com:9443:127.0.0.1 --resolve alt.example.com:9443:127.0.0.1 \
        "$@" 2>/dev/null | tr -d '\r' | sed -n 's/^alt-svc: //Ip'
}
for version in http1.1 http2; do
    check "$version says where HTTP/3 is" 'h3=":9443"; ma=86400' \
        "$(advertised --$version https://api.example.com:9443/hello)"
    check "$version says nothing for a name not served there" "" \
        "$(advertised --$version https://alt.example.com:9443/hello)"
done
check "HTTP/3 does not say where it is" "" \
    "$(advertised --http3-only https://api.example.com:9443/hello)"
check "cleartext does not say where HTTP/3 is" "" \
    "$(advertised -H 'Host: api.example.com' http://127.0.0.1:9080/hello)"
check "HTTP/3 request body" 200 \
    "$(curl_code --http3-only --cacert $fixtures/root.pem \
        --resolve api.example.com:9443:127.0.0.1 \
        --data-binary @"$work/upload.bin" https://api.example.com:9443/echo)"

# a request target whose percent escape is broken is not a URI: every protocol
# answers it 400, in the path and in the query, and never serves or drops it
for target in '/hel%ZZlo' '/hello?q=%ZZ' '/hello?q=%4'; do
    check "cleartext HTTP/1.1 answers 400 to $target" 400 \
        "$(curl_code --http1.1 -H 'Host: localhost' "http://127.0.0.1:9080$target")"
    check "cleartext HTTP/2 answers 400 to $target" 400 \
        "$(curl_code --http2-prior-knowledge -H 'Host: localhost' "http://127.0.0.1:9080$target")"
    for version in http1.1 http2 http3-only; do
        check "TLS $version answers 400 to $target" 400 \
            "$(curl_code --$version --cacert $fixtures/root.pem \
                --resolve api.example.com:9443:127.0.0.1 "https://api.example.com:9443$target")"
    done
done

# HTTP/1.1 cannot find the next request after a head it could not parse, so the
# 400 says the connection closes, the request behind it is never answered, and
# the server closes: the client reads end of stream, not a timeout
rejected="$(timeout 15 python3 - <<'PY'
import socket
s = socket.create_connection(('127.0.0.1', 9080), timeout=10)
s.sendall(b'GET /hello?q=%ZZ HTTP/1.1\r\nHost: localhost\r\n\r\n'
          b'GET /hello HTTP/1.1\r\nHost: localhost\r\n\r\n')
s.settimeout(5)
out, ending = b'', 'open'
try:
    while True:
        chunk = s.recv(65536)
        if not chunk:
            ending = 'closed'
            break
        out += chunk
except (socket.timeout, TimeoutError):
    pass
except ConnectionResetError:
    ending = 'reset'
s.close()
head = out.split(b'\r\n', 1)[0].decode('latin-1')
close = int(b'\r\nconnection: close\r\n' in out.lower())
print(f"{head}/{close}/{out.count(b'HTTP/1.1 ')}/{ending}")
PY
)"
check "HTTP/1.1 answers a malformed head 400, says close, reads nothing after it, and closes" \
    "HTTP/1.1 400 Bad Request/1/1/closed" "$rejected"

timeout 30 curl -sS --http3-only --cacert $fixtures/root.pem \
    --resolve api.example.com:9443:127.0.0.1 -o "$work/h3-large" \
    https://api.example.com:9443/files/large.txt >/dev/null 2>&1
if cmp -s "$large" "$work/h3-large"; then
    check "HTTP/3 multi-frame response is byte-identical" ok ok
else
    check "HTTP/3 multi-frame response is byte-identical" ok differs
fi

for version in http1.1 http2; do
    timeout 30 curl -sS --$version --cacert $fixtures/root.pem \
        --resolve api.example.com:9443:127.0.0.1 -o "$work/$version-proxied" \
        https://api.example.com:9443/public/files/large.txt >/dev/null 2>&1
    if cmp -s "$large" "$work/$version-proxied"; then
        check "$version over TLS proxies a body while the client is read" ok ok
    else
        check "$version over TLS proxies a body while the client is read" ok differs
    fi
done

timeout 30 curl -sS --http3-only --cacert $fixtures/root.pem \
    --resolve api.example.com:9443:127.0.0.1 -o "$work/h3-proxied" \
    https://api.example.com:9443/public/files/large.txt >/dev/null 2>&1
if cmp -s "$large" "$work/h3-proxied"; then
    check "HTTP/3 request waiting on an upstream is woken and completes" ok ok
else
    check "HTTP/3 request waiting on an upstream is woken and completes" ok differs
fi

# the origin sends back the body it was given, once with its length stated and
# once without
for version in http1.1 http2 http3-only; do
    check "$version sends an upstream no body where the client sent none" none \
        "$(curl_body --$version --cacert $fixtures/root.pem \
            --resolve api.example.com:9443:127.0.0.1 \
            https://api.example.com:9443/public/framing)"
    timeout 30 curl -sS --$version --cacert $fixtures/root.pem \
        --resolve api.example.com:9443:127.0.0.1 -o "$work/$version-echo" \
        --data-binary @"$large" https://api.example.com:9443/public/echo >/dev/null 2>&1
    if cmp -s "$large" "$work/$version-echo"; then
        check "$version uploads a body through the proxy" ok ok
    else
        check "$version uploads a body through the proxy" ok differs
    fi
    timeout 30 curl -sS --$version --cacert $fixtures/root.pem \
        --resolve api.example.com:9443:127.0.0.1 -o "$work/$version-stream" \
        -T - https://api.example.com:9443/public/echo < "$large" >/dev/null 2>&1
    if cmp -s "$large" "$work/$version-stream"; then
        check "$version uploads a body of unstated length through the proxy" ok ok
    else
        check "$version uploads a body of unstated length through the proxy" ok differs
    fi
    check "$version finishes an upload its upstream refused unread" 413 \
        "$(curl_whole --$version --cacert $fixtures/root.pem \
            --resolve api.example.com:9443:127.0.0.1 \
            --data-binary @"$large" https://api.example.com:9443/public/refuse)"
    check "$version finishes an upload hedge refused unread" 405 \
        "$(curl_whole --$version --cacert $fixtures/root.pem \
            --resolve api.example.com:9443:127.0.0.1 \
            --data-binary @"$large" https://api.example.com:9443/files/large.txt)"
    # curl holds the body back for longer than the request may take, so only a
    # go-ahead can bring it, and a refusal must not
    curl -sS --$version --cacert $fixtures/root.pem --max-time 10 --expect100-timeout 20 \
        --resolve api.example.com:9443:127.0.0.1 -o "$work/$version-expect" \
        -H 'Expect: 100-continue' \
        --data-binary @"$large" https://api.example.com:9443/public/echo >/dev/null 2>&1
    if cmp -s "$large" "$work/$version-expect"; then
        check "$version tells a waiting client to send its body" ok ok
    else
        check "$version tells a waiting client to send its body" ok differs
    fi
    check "$version refuses a waiting client before its body is sent" "405 0" \
        "$(curl -sS --$version --cacert $fixtures/root.pem --max-time 10 --expect100-timeout 20 \
            --resolve api.example.com:9443:127.0.0.1 -o /dev/null -H 'Expect: 100-continue' \
            -w '%{http_code} %{size_upload}' \
            --data-binary @"$large" https://api.example.com:9443/files/large.txt 2>/dev/null)"
done

# each upload is far past what the sockets on its way hold, so without a buffer of
# its own the first would stop the second
head -c 16000000 /dev/zero > "$work/upload.big"
head -c 6000000 /dev/zero > "$work/upload.beside"
for version in http2 http3-only; do
    result="$(timeout 30 curl -sS --$version --cacert $fixtures/root.pem \
        --parallel --resolve api.example.com:9443:127.0.0.1 \
        -o "$work/$version-slow" -w '%{num_connects} %{time_total} %{http_code}\n' \
        --data-binary @"$work/upload.big" https://api.example.com:9443/public/slow \
        --next -sS --$version --cacert $fixtures/root.pem \
        --resolve api.example.com:9443:127.0.0.1 -o "$work/$version-beside" \
        -w '%{num_connects} %{time_total} %{http_code}\n' \
        --data-binary @"$work/upload.beside" https://api.example.com:9443/public/echo \
        2>/dev/null \
        | awk '{ opened += $1; if (NR == 1) first = $2 < 1.5; whole += $3 == 200 }
            END { print opened, (first ? "ahead" : "behind"), whole }')"
    cmp -s "$work/upload.beside" "$work/$version-beside" || result="$result differs"
    check "$version takes an upload beside one its upstream is slow to read" \
        "1 ahead 2 16000000" "$result $(cat "$work/$version-slow")"
    check "$version stops an upload nobody reads" "200 stopped" \
        "$(timeout 30 curl -sS --$version --cacert $fixtures/root.pem \
            --resolve api.example.com:9443:127.0.0.1 -o /dev/null \
            -w '%{http_code} %{size_upload}' --data-binary @"$work/upload.big" \
            https://api.example.com:9443/hello 2>/dev/null \
            | awk '{ print $1, ($2 < 8000000 ? "stopped" : "sent " $2) }')"
done

check "a request refused before its body came is no error" 0 \
    "$(grep -c 'field collection changed' "$work/server.log")"

# past `max_body_bytes`, which is 16 MiB by default and bounds no response
head -c 20000000 /dev/zero > "$work/upload.over"
for version in http1.1 http2 http3-only; do
    # a client may see its connection close as it sends the rest
    check "$version answers a body declared over the limit" 413 \
        "$(timeout 30 curl -sS --$version --cacert $fixtures/root.pem -H 'Expect:' \
            --resolve api.example.com:9443:127.0.0.1 -o /dev/null -w '%{http_code}' \
            --data-binary @"$work/upload.over" https://api.example.com:9443/hello 2>/dev/null)"
    check "$version answers a body that grows over the limit" 413 \
        "$(timeout 30 curl -sS --$version --cacert $fixtures/root.pem -H 'Expect:' \
            --resolve api.example.com:9443:127.0.0.1 -o /dev/null -w '%{http_code}' \
            -X POST -T - https://api.example.com:9443/public/echo \
            < "$work/upload.over" 2>/dev/null)"
done
cp "$work/upload.over" "$long_file"
for version in http1.1 http2 http3-only; do
    for path in files public/files; do
        check "$version downloads /$path past the request limit" "200 20000000" \
            "$(timeout 30 curl -sS --$version --cacert $fixtures/root.pem \
                --resolve api.example.com:9443:127.0.0.1 -o /dev/null \
                -w '%{http_code} %{size_download}' \
                https://api.example.com:9443/$path/long.bin 2>/dev/null)"
    done
done
rm "$long_file"
# two requests on one connection: how many it opened, and what each was answered. the
# first is for $asked, /hello when it is not set
pair() {
    local version="$1"
    shift
    timeout 30 curl -sS --$version --cacert $fixtures/root.pem \
        --resolve api.example.com:9443:127.0.0.1 -o /dev/null \
        -w '%{num_connects} %{http_code}\n' "$@" "https://api.example.com:9443${asked:-/hello}" \
        --next -sS --$version --cacert $fixtures/root.pem \
        --resolve api.example.com:9443:127.0.0.1 -o /dev/null \
        -w '%{num_connects} %{http_code}\n' https://api.example.com:9443/hello 2>/dev/null \
        | awk '{ opened += $1; codes = codes " " $2 } END { print opened codes }'
}
for version in http1.1 http2 http3-only; do
    check "$version refuses a TRACE request with a body" "1 400 200" \
        "$(pair $version -X TRACE -d abc)"
    check "$version takes a TRACE request without one" "1 200 200" \
        "$(pair $version -X TRACE)"
done
# a head longer than most, and one past the limit. HTTP/1.1 closes after the second
long_cookie="Cookie: a=$(head -c 20000 /dev/zero | tr '\0' b)"
over_cookie="Cookie: a=$(head -c 40000 /dev/zero | tr '\0' b)"
many_fields="$(for i in $(seq 140); do echo "x-$i: 1"; done)"
for version in http1.1 http2 http3-only; do
    opened=1
    if [ "$version" = http1.1 ]; then opened=2; fi
    check "$version serves a 20 KB cookie" "1 200 200" "$(pair $version -H "$long_cookie")"
    check "$version answers a head past the limit with 431" "$opened 431 200" \
        "$(pair $version -H "$over_cookie")"
    check "$version answers a target past the limit with 414" "$opened 414 200" \
        "$(pair $version --url-query "$(head -c 9000 /dev/zero | tr '\0' b)")"
    # what the origin answers with is what it was sent
    kept="$(head -c 20000 /dev/zero | tr '\0' k)"
    if [ "/public/target/long $kept" = "$(timeout 30 curl -sS --$version \
        --cacert $fixtures/root.pem --resolve api.example.com:9443:127.0.0.1 \
        -H "x-kept: $kept" -d body https://api.example.com:9443/public/target/long)" ]; then
        check "$version passes a 20 KB field on" ok ok
    else
        check "$version passes a 20 KB field on" ok differs
    fi
    check "$version answers a head of too many fields with 431" "$opened 431 200" \
        "$(pair $version -H @- <<< "$many_fields")"
done
# what an upstream answers with has limits of its own, the same over every version
for version in http1.1 http2 http3-only; do
    check "$version passes a response's 20 KB field on" "200 20000" \
        "$(timeout 30 curl -sS --$version --cacert $fixtures/root.pem \
            --resolve api.example.com:9443:127.0.0.1 -o /dev/null \
            -w '%{http_code} %header{x-part-0}' \
            https://api.example.com:9443/public/head/1/20000 2>/dev/null \
            | awk '{ print $1, length($2) }')"
    check "$version passes a response's 100 fields on" "100" \
        "$(timeout 30 curl -sS --$version --cacert $fixtures/root.pem \
            --resolve api.example.com:9443:127.0.0.1 -o /dev/null -D - \
            https://api.example.com:9443/public/head/100/100 2>/dev/null \
            | grep -c '^x-part-')"
    check "$version answers a response head past the limit with 502" "1 502 200" \
        "$(asked=/public/head/1/40000 pair $version)"
    check "$version answers a response of too many fields with 502" "1 502 200" \
        "$(asked=/public/head/140/1 pair $version)"
done
sleep 0.5
check "the log names the limit each response head was past" "3 3" \
    "$(grep -c 'limit="server.limits.max_response_header_bytes"' "$work/server.log") $(
        grep -c 'limit="server.limits.max_response_header_count"' "$work/server.log")"
check "the log names each upstream that failed and why" "6 6" \
    "$(grep 'code="upstream_failed"' "$work/server.log" | grep 'reason="response_head_limit"' \
        | grep 'upstream="127.0.0.1:' | grep -c 'retried=true') $(
        grep 'code="upstream_failed"' "$work/server.log" | grep 'reason="response_head_limit"' \
        | grep 'upstream="127.0.0.1:' | grep -c 'retried=false')"
# a method is the upstream's to judge, up to what a target may have
long_method="$(printf 'A%.0s' $(seq 8193))"
for version in http1.1 http2 http3-only; do
    opened=1
    if [ "$version" = http1.1 ]; then opened=2; fi
    check "$version answers a method past the limit with 400" "$opened 400 200" \
        "$(pair $version -X "$long_method")"
    check "$version passes a method of any name on" "1 200 200" \
        "$(pair $version -X AAAAAAAAAABBBBBBBBBBCCCCCCCCCCDDDDDDDDDD)"
done

# trailers that arrive with their request, before its upstream is connected, are
# read while the head they follow is still to be sent
target="$(timeout 15 python3 - "$fixtures/root.pem" <<'PY'
import socket, ssl, sys

context = ssl.create_default_context(cafile=sys.argv[1])
context.set_alpn_protocols(["h2"])
connection = context.wrap_socket(socket.create_connection(("127.0.0.1", 9443)),
                                 server_hostname="api.example.com")
connection.settimeout(10)


def frame(kind, flags, stream, payload):
    return len(payload).to_bytes(3, "big") + bytes([kind, flags]) + stream.to_bytes(4, "big") + payload


def field(name, value):
    size = bytes([len(value)]) if len(value) < 127 else bytes([127, len(value) - 127])
    return bytes([0, len(name)]) + name + size + value


head = b"".join(field(*item) for item in (
    (b":method", b"POST"), (b":scheme", b"https"), (b":authority", b"api.example.com"),
    (b":path", b"/public/target/first"), (b"x-kept", b"kept")))
connection.sendall(b"PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n" + frame(4, 0, 0, b"") + frame(1, 4, 1, head)
                   + frame(0, 0, 1, b"body") + frame(1, 5, 1, field(b"x-late", b"Z" * 200)))
stream = connection.makefile("rb")
while len(header := stream.read(9)) == 9:
    payload = stream.read(int.from_bytes(header[:3], "big"))
    if header[3] == 0:
        print(payload.decode())
        break
    if header[3] in (3, 7) or (header[3] == 1 and header[4] & 1):
        print("no body, but a frame of type", header[3], "with", payload)
        break
PY
)"
check "TLS h2 trailers leave their request as it was" "/public/target/first kept" "$target"

timeout 30 curl -sS --http2 --cacert $fixtures/root.pem \
    --resolve api.example.com:9443:127.0.0.1 -o "$work/h2-large" \
    https://api.example.com:9443/files/large.txt >/dev/null 2>&1
if cmp -s "$large" "$work/h2-large"; then
    check "TLS h2 multi-frame response is byte-identical" ok ok
else
    check "TLS h2 multi-frame response is byte-identical" ok differs
fi

timeout 30 curl -sS --http1.1 --cacert $fixtures/root.pem \
    --resolve api.example.com:9443:127.0.0.1 -o "$work/h1-large" \
    https://api.example.com:9443/files/large.txt >/dev/null 2>&1
if cmp -s "$large" "$work/h1-large"; then
    check "TLS http/1.1 large response is byte-identical" ok ok
else
    check "TLS http/1.1 large response is byte-identical" ok differs
fi

# four slow downloads on one connection, the second given up half way. the rest
# must complete, each on the connection the first one made
cancel_one() {
    local args=() i
    for i in 1 2 3 4; do
        [ "$i" = 1 ] || args+=(--next)
        args+=(-sS "--$1" --cacert "$fixtures/root.pem" --limit-rate 100k
            --resolve api.example.com:9443:127.0.0.1 -o "$work/cancel-$i"
            -w '%{num_connects} %{exitcode}\n')
        [ "$i" = 2 ] && args+=(--max-time 1 --limit-rate 20k)
        args+=(https://api.example.com:9443/files/large.txt)
    done
    rm -f "$work"/cancel-?
    timeout 30 curl --parallel "${args[@]}" 2>/dev/null \
        | awk '{ connects += $1; $2 == 28 ? cancelled++ : $2 ? lost++ : served++ }
            END { printf "%d/%d/%d/%d", connects, served, cancelled, lost }'
    for i in 1 3 4; do
        cmp -s "$large" "$work/cancel-$i" || printf " %s differs" "$i"
    done
}

for version in http2 http3-only; do
    check "$version finishes the downloads beside a cancelled one" 1/3/1/0 \
        "$(cancel_one $version)"
done

# six requests over one connection, two of them large
codes="$(timeout 60 curl -sS --http2 --cacert $fixtures/root.pem \
    --resolve api.example.com:9443:127.0.0.1 \
    -o /dev/null -o "$work/m2" -o /dev/null -o "$work/m4" -o /dev/null -o /dev/null \
    -w '%{http_code}%{num_connects}' \
    https://api.example.com:9443/hello \
    https://api.example.com:9443/files/large.txt \
    https://api.example.com:9443/hello \
    https://api.example.com:9443/files/large.txt \
    https://api.example.com:9443/echo \
    https://api.example.com:9443/hello 2>/dev/null)"
check "TLS h2 multiplexes six requests on one connection" "200120002000200020002000" "$codes"
if cmp -s "$large" "$work/m2" && cmp -s "$large" "$work/m4"; then
    check "TLS h2 multiplexed large bodies are byte-identical" ok ok
else
    check "TLS h2 multiplexed large bodies are byte-identical" ok differs
fi

# twenty requests over one HTTP/1.1 connection
args=()
for _ in $(seq 20); do args+=(https://api.example.com:9443/hello -o /dev/null); done
codes="$(timeout 60 curl -sS --http1.1 --cacert $fixtures/root.pem \
    --resolve api.example.com:9443:127.0.0.1 -w '%{http_code}' "${args[@]}" 2>/dev/null)"
expected="$(printf '200%.0s' $(seq 20))"
check "TLS http/1.1 keeps one connection across twenty requests" "$expected" "$codes"

# --- SNI selection -----------------------------------------------------------

check "SNI selects the exact identity" 200 \
    "$(curl_code --http1.1 --cacert $fixtures/root.pem \
        --resolve alt.example.com:9443:127.0.0.1 https://alt.example.com:9443/hello)"
check "SNI falls back to the wildcard identity" 200 \
    "$(curl_code --http1.1 --cacert $fixtures/root.pem \
        --resolve other.example.com:9443:127.0.0.1 https://other.example.com:9443/hello)"

check "GnuTLS completes a TLS 1.3 handshake with ALPN" 0 \
    "$(timeout 15 gnutls-cli --port 9443 127.0.0.1 --x509cafile $fixtures/root.pem \
        --priority 'NORMAL:-VERS-ALL:+VERS-TLS1.3' --alpn http/1.1 \
        --sni-hostname api.example.com --verify-hostname api.example.com \
        </dev/null >/dev/null 2>&1; echo $?)"

request=$'GET /hello HTTP/1.1\r\nHost: api.example.com\r\nConnection: close\r\n\r\n'
first_session="$(printf '%s' "$request" | timeout 15 openssl s_client \
    -connect 127.0.0.1:9443 -servername api.example.com \
    -CAfile "$fixtures/root.pem" -alpn http/1.1 -tls1_3 -ign_eof \
    -sess_out "$work/session.pem" 2>&1)"
first_kind="$(printf '%s' "$first_session" | sed -n 's/^\(New\|Reused\), TLSv1.3.*/\1/p' | tail -1)"
if [ -s "$work/session.pem" ]; then saved=yes; else saved=no; fi
check "OpenSSL receives a TLS 1.3 session ticket" "New/yes" \
    "$first_kind/$saved"

second_session="$(printf '%s' "$request" | timeout 15 openssl s_client \
    -connect 127.0.0.1:9443 -servername api.example.com \
    -CAfile "$fixtures/root.pem" -alpn http/1.1 -tls1_3 -ign_eof \
    -sess_in "$work/session.pem" 2>&1)"
second_kind="$(printf '%s' "$second_session" | sed -n 's/^\(New\|Reused\), TLSv1.3.*/\1/p' | tail -1)"
check "OpenSSL resumes the saved TLS 1.3 session" Reused "$second_kind"

third_session="$(printf '%s' "$request" | timeout 15 openssl s_client \
    -connect 127.0.0.1:9443 -servername api.example.com \
    -CAfile "$fixtures/root.pem" -alpn http/1.1 -tls1_3 -ign_eof \
    -sess_in "$work/session.pem" 2>&1)"
third_kind="$(printf '%s' "$third_session" | sed -n 's/^\(New\|Reused\), TLSv1.3.*/\1/p' | tail -1)"
check "single-use replay falls back to a full TLS 1.3 handshake" New \
    "$third_kind"

# RFC 7301 section 3.2: a client that sends no ALPN extension is served without
# one, and the listener's HTTP/1.1 is the only protocol reachable that way
no_alpn="$(printf '%s' "$request" | timeout 15 openssl s_client \
    -connect 127.0.0.1:9443 -servername api.example.com \
    -CAfile "$fixtures/root.pem" -tls1_3 -ign_eof 2>&1)"
no_alpn_code="$(printf '%s' "$no_alpn" | sed -n 's#^HTTP/1.1 \([0-9]*\).*#\1#p' | head -1)"
no_alpn_alert="$(printf '%s' "$no_alpn" | sed -n 's/.*SSL alert number \([0-9]*\).*/\1/p' | head -1)"
check "a TLS client offering no ALPN is served HTTP/1.1" "200/none" \
    "${no_alpn_code:-none}/${no_alpn_alert:-none}"

# --- protocol-correct refusals ----------------------------------------------

check "a TLS 1.2 client is refused with protocol_version" 70 \
    "$(alert_of -connect 127.0.0.1:9443 -servername api.example.com \
        -CAfile $fixtures/root.pem -tls1_2)"
check "a client offering only h3 is refused with no_application_protocol" 120 \
    "$(alert_of -connect 127.0.0.1:9443 -servername api.example.com \
        -CAfile $fixtures/root.pem -alpn h3 -tls1_3)"

check "an HTTP/1 request to an HTTP/2 listener is refused" "" \
    "$(raw_exchange 9082 'GET /hello HTTP/1.1\r\nHost: h2only.test\r\n\r\n')"

# --- the PROXY protocol ------------------------------------------------------

reply="$(raw_exchange 9081 'PROXY TCP4 203.0.113.9 198.51.100.2 5000 443\r\nGET /hello HTTP/1.1\r\nHost: proxied.test\r\nConnection: close\r\n\r\n')"
case "$reply" in
    "HTTP/1.1 200 OK"*) check "a trusted PROXY header is decoded and served" ok ok ;;
    *) check "a trusted PROXY header is decoded and served" ok "${reply%%$'\r'*}" ;;
esac

check "a required PROXY header that never arrives closes the connection" "" \
    "$(raw_exchange 9081 'GET /hello HTTP/1.1\r\nHost: proxied.test\r\n\r\n')"
check "a malformed PROXY header is refused" "" \
    "$(raw_exchange 9081 'PROXY TCP4 203.0.113.999 198.51.100.2 5000 443\r\nGET /hello HTTP/1.1\r\nHost: proxied.test\r\n\r\n')"
check "an HTTP/2 preface behind a trusted PROXY header is served" 200 \
    "$(curl_code --http2-prior-knowledge -H 'Host: proxied.test' \
        --haproxy-protocol http://127.0.0.1:9081/hello)"

# --- compression -------------------------------------------------------------

start_server test/interop/compress.toml || exit 1

seq 2000 > "$ready_file"
echo "compressed beforehand" | gzip > "$ready_file.gz"

# asks for a path with fields of its own: the head to one file, the body to another
compress_get() {
    local version="$1" path="$2"
    shift 2
    timeout 30 curl -sS --"$version" --cacert $fixtures/root.pem \
        --resolve api.example.com:9443:127.0.0.1 -D "$work/compress.head" \
        -o "$work/compress.body" "$@" "https://api.example.com:9443$path" 2>/dev/null
}

# what the head says of the form it is in
compress_head() {
    tr -d '\r' < "$work/compress.head" | tr 'A-Z' 'a-z' \
        | grep -E '^(content-encoding|vary|content-length|accept-ranges|content-range):' \
        | sed 's/: /=/' | sort | paste -sd' '
}

# whether a path decodes to what is sent to a client that takes no coding
compress_same() {
    compress_get "$1" "$2" || return
    cp "$work/compress.body" "$work/compress.plain"
    compress_get "$1" "$2" -H 'Accept-Encoding: gzip' || return
    gzip -dc < "$work/compress.body" 2>/dev/null | cmp -s - "$work/compress.plain" || return
    echo "$(compress_head) from $(stat -c %s "$work/compress.plain")"
}

# when the events of a compressed stream could be decoded, in tenths of a second after
# the first
compress_events() {
    timeout 30 curl -sSN --"$1" --cacert $fixtures/root.pem \
        --resolve api.example.com:9443:127.0.0.1 -H 'Accept-Encoding: gzip' \
        https://api.example.com:9443/public/events 2>/dev/null | python3 -c '
import sys, time, zlib
decoder, seen, start = zlib.decompressobj(31), [], None
while piece := sys.stdin.buffer.read1(65536):
    text = decoder.decompress(piece).decode().split()
    start = start or time.time()
    if text: seen.append((round((time.time() - start) * 2), text[-1]))
print(*[f"{at}:{event}" for at, event in seen], decoder.eof)'
}

for version in http1.1 http2 http3-only; do
    check "$version compresses a fixed response" \
        "content-encoding=gzip vary=accept-encoding from 17" "$(compress_same $version /)"
    check "$version compresses a file" \
        "content-encoding=gzip vary=accept-encoding from 156000" \
        "$(compress_same $version /files/large.txt)"
    check "$version compresses a proxied response" \
        "content-encoding=gzip vary=accept-encoding from 156000" \
        "$(compress_same $version /public/files/large.txt)"
    check "$version compresses a response from the cache" \
        "content-encoding=gzip vary=accept-encoding from 70000" \
        "$(compress_same $version /stored/$version)"
    check "$version sends each event as it is compressed" "0:0 1:1 2:2 True" \
        "$(compress_events $version)"
    compress_get $version /public/cut -H 'Accept-Encoding: gzip'
    check "$version never ends a compressed response that broke off" "failed failed" \
        "$([ $? -eq 0 ] && echo ended || echo failed) $(gzip -t < "$work/compress.body" 2>/dev/null && echo whole || echo failed)"

    compress_get $version /short -H 'Accept-Encoding: gzip'
    check "$version leaves a short response" "content-length=17" "$(compress_head)"
    compress_get $version /files/ready.txt -H 'Accept-Encoding: gzip'
    check "$version sends a file that is compressed already" "compressed beforehand" \
        "$(gzip -dc < "$work/compress.body" 2>/dev/null)"
    compress_get $version /files/large.txt -H 'Accept-Encoding: gzip' -H 'Range: bytes=0-9'
    check "$version sends a range of the plain form" \
        "accept-ranges=bytes content-length=10 content-range=bytes 0-9/156000 vary=accept-encoding" \
        "$(compress_head)"
    compress_get $version /files/large.txt -H 'Accept-Encoding: gzip' -I
    tag="$(tr -d '\r' < "$work/compress.head" | sed -n 's/^etag: //p')"
    check "$version tells a HEAD request the same" \
        "content-encoding=gzip vary=accept-encoding W/" "$(compress_head) ${tag:0:2}"
    compress_get $version /files/large.txt -H 'Accept-Encoding: gzip' -H "If-None-Match: $tag"
    check "$version revalidates the compressed form" "304 $tag" \
        "$(tr -d '\r' < "$work/compress.head" | sed -n '1s/^[^ ]* \([0-9]*\).*/\1/p') $(tr -d '\r' < "$work/compress.head" | sed -n 's/^etag: //p')"
done
rm -f "$ready_file" "$ready_file.gz"

# --- a policy with no default identity --------------------------------------

start_server test/interop/no-default.toml || exit 1

check "a known server name is served when no default is configured" 200 \
    "$(curl_code --http1.1 --cacert $fixtures/root.pem \
        --resolve api.example.com:9444:127.0.0.1 https://api.example.com:9444/hello)"
check "an unmatched server name is refused with unrecognized_name" 112 \
    "$(alert_of -connect 127.0.0.1:9444 -servername nowhere.invalid \
        -CAfile $fixtures/root.pem -alpn http/1.1 -tls1_3)"

stop_server

start_server test/interop/telemetry.toml interop-secret || exit 1
check "the public listener does not expose administration routes" public \
    "$(timeout 30 curl -sS -H 'Host: localhost' http://127.0.0.1:9087/ready 2>/dev/null)"
check "the administration listener rejects a wrong bearer token" 401 \
    "$(curl_code -H 'Authorization: Bearer wrong' http://127.0.0.1:9088/ready)"
challenge="$(timeout 30 curl -sS -D - -o /dev/null \
    -H 'Authorization: Bearer wrong' http://127.0.0.1:9088/ready 2>/dev/null \
    | tr -d '\r' | awk 'tolower($1) == "www-authenticate:" { print $2 }')"
check "an authentication failure returns a bearer challenge" Bearer "$challenge"
ready="$(timeout 30 curl -sS -H 'Authorization: Bearer interop-secret' \
    http://127.0.0.1:9088/ready 2>/dev/null)"
check "the authenticated administration listener reports readiness" \
    '{"ready":true}' "$ready"
metrics="$(timeout 30 curl -sS -H 'Authorization: Bearer interop-secret' \
    http://127.0.0.1:9088/metrics 2>/dev/null)"
case "$metrics" in
    *hedge_requests_total*) check "the administration listener renders live metrics" ok ok ;;
    *) check "the administration listener renders live metrics" present missing ;;
esac
timeout 30 curl -sS -o /dev/null -H 'Host: localhost' \
    -H 'traceparent: 00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01' \
    http://127.0.0.1:9087/trace 2>/dev/null
stop_server
if grep -q 'kind="access".*trace_id="4bf92f3577b34da6a3ce929d0e0e4736"' \
    "$work/server.log"; then
    check "an incoming W3C trace reaches the flushed access log" ok ok
else
    check "an incoming W3C trace reaches the flushed access log" present missing
fi

# --- disabled cache resources ------------------------------------------------

fd_target_count() {
    local pattern="$1"
    local count=0
    local link
    for link in /proc/"$server_pid"/fd/*; do
        if readlink "$link" 2>/dev/null | grep -q "$pattern"; then
            count=$((count + 1))
        fi
    done
    echo "$count"
}

start_server test/interop/cache-disabled.toml || exit 1
disabled_vmsize="$(awk '/^VmSize:/ { print $2 }' /proc/"$server_pid"/status)"
check "disabled cache still serves the configured route" 200 \
    "$(curl_code --http1.1 -H 'Host: localhost' http://127.0.0.1:9086/)"
# the supervisor and one thread per serving worker, and nothing for a cache
workers="$(sed -n 's/^hedge: workers \([0-9][0-9]*\)$/\1/p' "$work/server.log")"
check "startup names its serving workers" yes "$([ -n "$workers" ] && echo yes || echo no)"
check "disabled cache starts no thread of its own" "$((${workers:-0} + 1))" \
    "$(awk '/^Threads:/ { print $2 }' /proc/"$server_pid"/status)"
check "disabled cache opens no timer" 0 "$(fd_target_count 'anon_inode:\[timerfd\]')"
# nothing happens, so no thread of the process runs: the supervisor and every
# worker sleep until a signal, a connection or a deadline. a tick is 10 ms, so
# one second may account a stray one
idle_ticks() { awk '{ print $14 + $15 }' /proc/"$server_pid"/stat; }
ticks_before="$(idle_ticks)"
sleep 1
ticks_spent=$(( $(idle_ticks) - ticks_before ))
check "an idle server spends no CPU" yes "$([ "$ticks_spent" -le 1 ] && echo yes || echo "no ($ticks_spent ticks)")"
check "disabled cache opens no cache root" 0 \
    "$(fd_target_count 'hedge-disabled-cache-must-not-open')"
stop_server

start_server test/interop/cache-enabled.toml || exit 1
enabled_vmsize="$(awk '/^VmSize:/ { print $2 }' /proc/"$server_pid"/status)"
if [ $((enabled_vmsize - disabled_vmsize)) -ge 200000 ]; then
    check "disabled cache allocates no cache arena" ok ok
else
    check "disabled cache allocates no cache arena" ">=200000 KiB delta" \
        "$((enabled_vmsize - disabled_vmsize)) KiB delta"
fi
stop_server

# --- the log's stream --------------------------------------------------------

# where the record of one request goes, as `<on stdout>/<on stderr>`
log_streams() {
    local config="$work/log.toml"
    sed "s|^logs = true|logs = true\nlog_stream = \"$1\"|" \
        test/interop/telemetry.toml > "$config"
    [ "$1" = default ] && cp test/interop/telemetry.toml "$config"
    HEDGE_ADMIN_TOKEN=interop-secret "$binary" "$config" \
        > "$work/log.out" 2> "$work/log.err" &
    local pid=$!
    for _ in $(seq 60); do
        grep -q '^hedge: ready' "$work/log.out" 2>/dev/null && break
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.1
    done
    curl_code -H 'Host: localhost' http://127.0.0.1:9087/logged > /dev/null
    kill -TERM "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
    echo "$(grep -c 'level=INFO.*request completed' "$work/log.out")/$(grep -c 'level=' "$work/log.err")"
}

check "the log goes to standard output by default" 1/0 "$(log_streams default)"
check "log_stream sends the log to standard error" 0/1 "$(log_streams stderr)"

# --- the log's format --------------------------------------------------------

# the records of a request that fits and of one longer than a record may be, as a
# JSON parser reads them
log_json() {
    local config="$work/log-json.toml"
    sed "s|^logs = true|logs = true\nlog_format = \"json\"|" \
        test/interop/telemetry.toml > "$config"
    HEDGE_ADMIN_TOKEN=interop-secret "$binary" "$config" \
        > "$work/log.out" 2> "$work/log.err" &
    local pid=$!
    for _ in $(seq 60); do
        grep -q '^hedge: ready' "$work/log.out" 2>/dev/null && break
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.1
    done
    curl_code -H 'Host: localhost' http://127.0.0.1:9087/logged > /dev/null
    curl_code -H 'Host: localhost' "http://127.0.0.1:9087/$(printf 'x%.0s' $(seq 1500))" > /dev/null
    kill -TERM "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
    python3 - "$work/log.out" <<'PY'
import json, sys
lines = [line for line in open(sys.argv[1]) if not line.startswith("hedge: ")]
records = [json.loads(line) for line in lines]
kept, cut = [r for r in records if r["message"] == "request completed"]
print(all({"timestamp", "level", "message"} <= r.keys() for r in records),
      kept["level"], type(kept["status"]).__name__, kept["target"], "truncated" in kept,
      cut["truncated"], cut["status"] == kept["status"], "target" in cut, max(map(len, lines)) <= 1024)
PY
}

check "json log records parse, and a long one is cut to a whole object" \
    "True info int /logged False True True False True" "$(log_json)"

# --- shutdown ------------------------------------------------------------------
#
# these legs assert the exit status, because that is the only place the outcome
# of a shutdown is visible to whoever supervises the process. a drain that
# abandoned live exchanges must not look like a clean one.

shutdown_exit() {
    # $1 "idle", "held" or "held-h3": whether a peer holds a request open across
    # the signal, and over which transport
    local log="$work/shutdown.log"
    "$binary" test/interop/shutdown.toml > "$log" 2>&1 &
    local pid=$!
    local ready=1
    for _ in $(seq 60); do
        if grep -q '^hedge: ready' "$log" 2>/dev/null; then ready=0; break; fi
        if ! kill -0 "$pid" 2>/dev/null; then break; fi
        sleep 0.1
    done
    if [ "$ready" -ne 0 ]; then
        kill -9 "$pid" 2>/dev/null
        echo "not-ready"
        return
    fi
    local holder=""
    if [ "$1" = "held" ]; then
        python3 -c '
import socket, sys, time
s = socket.create_connection(("127.0.0.1", 9085), timeout=5)
# a request head that is never terminated: the connection is live and the
# exchange can never complete on its own
s.sendall(b"GET /hello HTTP/1.1\r\nHost: localhost\r\n")
sys.stderr.write("held\n")
sys.stderr.flush()
time.sleep(30)
' 2>"$work/holder.log" &
        holder=$!
        for _ in $(seq 60); do
            if grep -q held "$work/holder.log" 2>/dev/null; then break; fi
            sleep 0.1
        done
    elif [ "$1" = "held-h3" ]; then
        # an HTTP/3 request whose body never ends: the QUIC connection and its
        # session are live at the signal, and the drain deadline tears them down
        # on the real driver. the session has to reach CLOSED for the connection
        # to be released, so the stop reports the abandoned exchange and no
        # teardown failure
        (sleep 30 | curl -sS --http3-only --cacert "$fixtures/root.pem" \
            --resolve api.example.com:9085:127.0.0.1 -T - -o /dev/null \
            https://api.example.com:9085/hello >/dev/null 2>&1) &
        holder=$!
        # nothing is logged until a request ends, so the request is given time
        # to arrive: the local handshake takes tens of milliseconds
        sleep 1.5
    else
        # a client that completes and goes away before the signal
        curl -sS -o /dev/null --max-time 10 -H 'Host: localhost' \
            http://127.0.0.1:9085/hello 2>/dev/null
    fi
    kill -TERM "$pid" 2>/dev/null
    local code=0
    wait "$pid"; code=$?
    if [ -n "$holder" ]; then
        pkill -P "$holder" 2>/dev/null
        kill "$holder" 2>/dev/null; wait "$holder" 2>/dev/null
    fi
    if grep -q 'teardown calls failed' "$log" 2>/dev/null; then
        echo "$code/teardown-failed"
    else
        echo "$code"
    fi
}

# --- reload -------------------------------------------------------------------

reload_rebuilds_services() {
    local config="$work/reload.toml"
    sed -e 's|^path = "/hello"|path = "/**"|' \
        -e 's|reload-v1|reload-v2|' \
        test/interop/reload.toml > "$work/wide.toml"
    cp test/interop/reload.toml "$config"
    "$binary" "$config" > "$work/reload.log" 2>&1 &
    local pid=$!
    for _ in $(seq 60); do
        grep -q '^hedge: ready' "$work/reload.log" 2>/dev/null && break
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.1
    done
    local before
    before="$(curl_code -H 'Host: localhost' http://127.0.0.1:9086/other)"
    python3 - "$work/held.ready" "$work/held.go" "$work/held.response" <<'PY' &
import pathlib, socket, sys, time
ready, go, response = map(pathlib.Path, sys.argv[1:])
s = socket.create_connection(('127.0.0.1', 9086), timeout=10)
s.sendall(b'GET /hello HTTP/1.1\r\nHost: localhost\r\n')
ready.touch()
for _ in range(200):
    if go.exists(): break
    time.sleep(0.01)
s.sendall(b'\r\n')
s.settimeout(10)
data = b''
try:
    while True:
        part = s.recv(65536)
        if not part: break
        data += part
except TimeoutError:
    pass
s.close()
response.write_bytes(data)
PY
    local holder=$!
    for _ in $(seq 100); do
        [ -f "$work/held.ready" ] && break
        sleep 0.01
    done
    cp "$work/wide.toml" "$config"
    kill -HUP "$pid" 2>/dev/null
    local after=""
    for _ in $(seq 80); do
        after="$(curl -sS -H 'Host: localhost' http://127.0.0.1:9086/other 2>/dev/null)"
        [ "$after" = "reloaded" ] && break
        sleep 0.1
    done
    local held_roots=0
    for link in /proc/"$pid"/fd/*; do
        readlink "$link" 2>/dev/null | grep -q '/test/interop/reload-v' \
            && held_roots=$((held_roots + 1))
    done
    touch "$work/held.go"
    wait "$holder" 2>/dev/null
    local old="wrong"
    grep -q 'served' "$work/held.response" && old="served"
    local retired_roots=0
    for _ in $(seq 80); do
        retired_roots=0
        for link in /proc/"$pid"/fd/*; do
            readlink "$link" 2>/dev/null | grep -q '/test/interop/reload-v' \
                && retired_roots=$((retired_roots + 1))
        done
        [ "$retired_roots" -le "$(sed -n 's/^hedge: workers \([0-9][0-9]*\)$/\1/p' "$work/reload.log")" ] && break
        sleep 0.05
    done
    local repeated=0
    for i in $(seq 1 12); do
        local root="reload-v2"
        local expected="reloaded"
        if [ $((i % 2)) = 1 ]; then root="reload-v1"; expected="served"; fi
        sed "s|reload-v2|$root|" "$work/wide.toml" > "$work/next.toml"
        cp "$work/next.toml" "$config"
        kill -HUP "$pid" 2>/dev/null
        local current=""
        for _ in $(seq 80); do
            current="$(curl -sS -H 'Host: localhost' http://127.0.0.1:9086/other 2>/dev/null)"
            [ "$current" = "$expected" ] && break
            sleep 0.05
        done
        [ "$current" = "$expected" ] || break
        repeated=$i
    done
    kill -TERM "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
    # each worker opens the static root of each generation it serves: while the
    # held request pins the old generation on its worker, every worker holds the
    # new root and that one the old as well, and once it retires, one each
    local workers
    workers="$(sed -n 's/^hedge: workers \([0-9][0-9]*\)$/\1/p' "$work/reload.log")"
    echo "$before/$old/$after/$repeated/$((held_roots - ${workers:-0}))/$((retired_roots - ${workers:-0}))"
}

# the binary finds an included file from the one that names it, and reads it again at a
# reload
include_is_read_again() {
    mkdir -p "$work/include/sites"
    printf 'include = ["sites/site.toml"]\n[server]\nname = "hedge-include"\n' \
        > "$work/include/hedge.toml"
    sed '1,/^drain_ms/d' test/interop/reload.toml > "$work/include/sites/site.toml"
    "$binary" "$work/include/hedge.toml" > "$work/include.log" 2>&1 &
    local pid=$!
    for _ in $(seq 60); do
        grep -q '^hedge: ready' "$work/include.log" 2>/dev/null && break
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.1
    done
    local before after
    before="$(curl -sS --max-time 5 -H 'Host: localhost' http://127.0.0.1:9086/hello 2>/dev/null)"
    sed -i 's|reload-v1|reload-v2|' "$work/include/sites/site.toml"
    kill -HUP "$pid" 2>/dev/null
    for _ in $(seq 60); do
        after="$(curl -sS --max-time 5 -H 'Host: localhost' http://127.0.0.1:9086/hello 2>/dev/null)"
        [ "$after" != "$before" ] && break
        sleep 0.1
    done
    kill -TERM "$pid" 2>/dev/null
    wait "$pid"
    echo "$before/$after/$?"
}

check "an included file is read at start and at a reload" \
    "$(cat test/interop/reload-v1/hello)/$(cat test/interop/reload-v2/hello)/0" \
    "$(include_is_read_again)"

check "service reload pins the old generation and reclaims twelve replacements" \
    "404/served/reloaded/12/1/0" "$(reload_rebuilds_services)"

check "a stop with no work in flight drains cleanly" 0 "$(shutdown_exit idle)"
check "a stop with a peer mid-request reports the abandoned exchange" 75 \
    "$(shutdown_exit held)"
check "a stop with an HTTP/3 peer mid-request releases the session at the drain deadline" 75 \
    "$(shutdown_exit held-h3)"

echo
echo "$passed passed, $failed failed"
if [ "$failed" -ne 0 ]; then exit 1; fi
