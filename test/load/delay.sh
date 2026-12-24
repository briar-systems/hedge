#!/usr/bin/env bash
# large HTTP/3 transfers over a link with a round trip
#
# loopback has no delay, so nothing there shows a server that sends one buffer
# for each acknowledgment. such a server moves 1 MiB over a 50 ms link in 13 s
# and one that fills its congestion window in half a second (#527). the lane
# gives itself a network namespace, delays the loopback in it, and counts what a
# transfer takes in round trips, so a slow machine does not change the verdict.

set -u

if [ -z "${LOAD_DELAY_INSIDE:-}" ]; then
    LOAD_DELAY_INSIDE=1 exec unshare --user --map-root-user --net bash "$0" "$@"
fi

binary="${HEDGE_BINARY:-out/linux-x86_64/release/bin/hedge}"
rtt_ms="${LOAD_DELAY_RTT_MS:-50}"
runs="${LOAD_DELAY_RUNS:-10}"
# one round trip, and what the crypto takes
handshake_trips="${LOAD_DELAY_HANDSHAKE_TRIPS:-1.7}"
# the most round trips a transfer may take from the first byte of the dial. the
# handshake and the request take two of them
download_trips="${LOAD_DELAY_DOWNLOAD_TRIPS:-12}"
upload_trips="${LOAD_DELAY_UPLOAD_TRIPS:-26}"

. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# an upstream that takes a body whole and sends it back
origin_pid=""
start_origin() {
    python3 -c 'import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
class Origin(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    disable_nagle_algorithm = True
    def log_message(self, *_):
        pass
    def do_POST(self):
        body = self.rfile.read(int(self.headers["content-length"]))
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Origin).serve_forever()' "$1" \
        >"$work/origin.log" 2>&1 &
    origin_pid=$!
}
trap 'if [ -n "$origin_pid" ]; then kill "$origin_pid"; fi; cleanup_load' EXIT

BODY_BYTES=1048576
CLEARTEXT_PORT=19180
SECURE_PORT=19181
QUIC_PORT=19182
ORIGIN_PORT=19183

# UDP alone is delayed, so the upstream is as near as it would be
{ ip link set lo up \
    && tc qdisc add dev lo root handle 1: prio \
    && tc qdisc add dev lo parent 1:3 netem delay "$((rtt_ms * 500))us" limit 100000 \
    && tc filter add dev lo parent 1: protocol ip prio 1 u32 match ip protocol 17 0xff flowid 1:3 \
    && tc filter add dev lo parent 1: protocol ip prio 2 u32 match ip protocol 6 0xff flowid 1:1
} || { echo "could not delay the loopback"; exit 1; }

prepare_load
write_config "$work/hedge.toml" "" "$CLEARTEXT_PORT" "$SECURE_PORT" "$QUIC_PORT" "" \
    "[server.features]
proxy = true

[service.echo]
kind = \"proxy\"
upstream = \"127.0.0.1:$ORIGIN_PORT\"" "" \
    "[[route]]
name = \"echo\"
host = \"site\"
path = \"/echo\"
service = \"echo\""
start_origin "$ORIGIN_PORT"
start_hedge "$work/hedge.toml"

echo "binary $binary"
echo "rtt=${rtt_ms}ms body=${BODY_BYTES}B runs=$runs"
echo

# the slowest of the runs, in round trips, by curl's time to `$2`
slowest_trips() {
    local path="$1" timer="$2" i
    shift 2
    for i in $(seq "$runs"); do
        "$h3curl" --http3-only --insecure --silent --max-time 30 \
            --resolve "localhost:$QUIC_PORT:127.0.0.1" -o "$work/out" \
            -w "%{http_code} %{size_download} %{$timer}\n" "$@" \
            "https://localhost:$QUIC_PORT/$path"
    done | awk -v runs="$runs" -v bytes="$BODY_BYTES" -v rtt="$rtt_ms" '
        $1 == 200 && $2 == bytes { whole++; if ($3 > most) most = $3 }
        END { if (whole == runs) printf "%.1f", most * 1000 / rtt; else print "lost" }'
}

# within_trips TRIPS LIMIT
within_trips() {
    awk -v trips="$1" -v most="$2" 'BEGIN { exit !(trips != "lost" && trips + 0 <= most) }'
}

# the server's flight answers the client's first, with no Retry between (#534)
trips="$(slowest_trips body time_appconnect)"
echo "handshake: slowest of $runs took $trips round trips"
within_trips "$trips" "$handshake_trips"
report $? "a client finishes its handshake within $handshake_trips round trips"

trips="$(slowest_trips body time_total)"
echo "download: slowest of $runs took $trips round trips"
within_trips "$trips" "$download_trips"
report $? "1 MiB arrives within $download_trips round trips"

# the upstream answers when it has the whole body
trips="$(slowest_trips echo time_starttransfer --data-binary @"$work/content/body")"
echo "upload: slowest of $runs took $trips round trips"
within_trips "$trips" "$upload_trips"
report $? "1 MiB is taken within $upload_trips round trips"

if stop_hedge; then
    report 0 "hedge stops cleanly after the delayed transfers"
else
    failed=$((failed + 1))
fi

echo
echo "$passed passed, $failed failed"
if [ "$failed" -ne 0 ]; then exit 1; fi
