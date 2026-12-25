#!/bin/bash
# run a built hedge against an authority that it knows only by name, over https:
#
#   HEDGE_BINARY=<path> unshare --user --map-root-user --net --mount \
#       bash test/acme/harness/by-name.sh
#
# it needs namespaces of its own, since it answers dns on port 53 and puts itself
# into resolv.conf. the first part has a name server that never answers, so hedge
# has to serve, and to stop, with a lookup under way. the second has one that does,
# and a certificate has to be issued and served.
set -u

root=$(CDPATH= cd -- "$(dirname -- "$0")/../../.." && pwd)
harness="$root/test/acme/harness"
tools="$root/.tools"
bin="$tools/gopath/bin"
work=$(mktemp -d)
failed=0
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$work"' EXIT

"$harness/build.sh" || exit 1
cd "$root" || exit 1

ip link set lo up
echo "nameserver 127.0.0.1" > "$work/resolv.conf"
mount --bind "$work/resolv.conf" /etc/resolv.conf || exit 1
sed "s#@TOOLS@#$tools#; s#@RUN@#$work#" "$harness/by-name.toml" > "$work/hedge.toml"

check() {
    if [ "$2" = "$3" ]; then echo "ok      $1"; return; fi
    echo "FAILED  $1: $2, not $3"
    failed=1
}

serve() {
    "$HEDGE_BINARY" "$work/hedge.toml" > "$work/$1.log" 2>&1 &
    hedge=$!
    for _ in $(seq 50); do grep -q "hedge: ready" "$work/$1.log" && break; sleep 0.1; done
}

# the exit status, or "late" where it takes longer than a second
stop() {
    kill -TERM "$hedge"
    for _ in $(seq 20); do kill -0 "$hedge" 2>/dev/null || break; sleep 0.05; done
    if kill -0 "$hedge" 2>/dev/null; then echo late; else wait "$hedge"; echo $?; fi
}

python3 "$harness/hole.py" &
hole=$!
serve dark
sleep 1
check "it serves without dns" \
    "$(curl -s -H "host: site.test" http://127.0.0.1:5002/)" "hello"
stop > "$work/stopped"
check "it stops with a lookup under way" "$(cat "$work/stopped")" 0

kill "$hole"
"$bin/pebble-challtestsrv" -http01 "" -tlsalpn01 "" -https01 "" -defaultIPv6 "" \
    -dnsserver ":53" -doh "" -management ":8055" > "$work/dns.log" 2>&1 &
(cd "$tools" && PEBBLE_VA_NOSLEEP=1 PEBBLE_WFE_NONCEREJECT=0 exec "$bin/pebble" \
    -config "$tools/test/config/pebble-config.json" -dnsserver 127.0.0.1:53) > "$work/pebble.log" 2>&1 &
sleep 1
serve light
for _ in $(seq 100); do grep -q "ready for site.test" "$work/light.log" && break; sleep 0.1; done
issuer=$(echo | openssl s_client -connect 127.0.0.1:9443 -servername site.test 2>/dev/null \
    | openssl x509 -noout -issuer 2>/dev/null)
check "it serves a certificate from the authority" "${issuer:0:29}" "issuer=CN=Pebble Intermediate"
stop > "$work/stopped"
check "it stops" "$(cat "$work/stopped")" 0
[ "$failed" = 0 ] || cat "$work"/*.log
exit $failed
