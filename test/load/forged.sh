#!/usr/bin/env bash
# QUIC handshakes from forged addresses, beside clients that are there
#
# hedge serves a new client without a Retry while it can afford to (#534), so
# anyone who forges addresses can make it start handshakes nobody finishes.
# those may hold a fixed part of max_handshakes and no more, and past it hedge
# asks for a Retry, which a forger never sees. the lane dials from loopback
# addresses that read nothing and asserts that:
#
#   the handshakes they hold stay within that part
#
#   clients that answer are all served meanwhile, at a rate near the one they
#   get alone. it is a ratio taken inside one run

set -u

binary="${HEDGE_BINARY:-out/linux-x86_64/release/bin/hedge}"
# forged dials a second, and for how many seconds
forged_rate="${LOAD_FORGED_RATE:-500}"
forged_seconds="${LOAD_FORGED_SECONDS:-8}"
clients="${LOAD_FORGED_CLIENTS:-3000}"
# a quarter of the default max_handshakes
forged_cap="${LOAD_FORGED_CAP:-64}"
# the part of their rate alone that the clients keep
kept="${LOAD_FORGED_KEPT:-0.5}"

. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
forger_pid=""
trap 'if [ -n "$forger_pid" ]; then kill "$forger_pid" 2>/dev/null; fi; cleanup_load' EXIT

CLEARTEXT_PORT=19190
SECURE_PORT=19191
QUIC_PORT=19192
ADMIN_PORT=19193

prepare_load
if ! resolve_h3load; then exit 1; fi

export HEDGE_ADMIN_TOKEN=forged-secret
write_config "$work/forged.toml" "max_connections_per_peer = $((clients * 4))" \
    "$CLEARTEXT_PORT" "$SECURE_PORT" "$QUIC_PORT" "" \
    "[[listener]]
name = \"admin\"
address = \"127.0.0.1:$ADMIN_PORT\"
protocols = [\"http/1.1\"]

[secret.admin-token]
provider = \"env\"
key = \"HEDGE_ADMIN_TOKEN\"

[telemetry]
metrics = true

[admin]
enabled = true
listener = \"admin\"
auth_secret = \"admin-token\"
max_response_bytes = 8192"
start_hedge "$work/forged.toml"

echo "binary $binary"
echo "forged_rate=$forged_rate/s forged_seconds=$forged_seconds clients=$clients"
echo

in_flight() {
    curl -sS -H "Authorization: Bearer $HEDGE_ADMIN_TOKEN" \
        "http://127.0.0.1:$ADMIN_PORT/metrics" \
        | awk '$1 == "hedge_quic_handshakes_in_flight" { print $2 }'
}

# dial the clients at once. prints how many connected and how many a second
dial() {
    "$h3load" -address "127.0.0.1:$QUIC_PORT" -connections "$clients" \
        -connect-timeout 20s -serve=false -label "$1" >"$work/$1.out" 2>&1
    awk '/: connected=/ { split($2, c, "[=/]"); sub("s$", "", $4)
        printf "%d %.0f\n", c[2], c[2] / ($4 > 0 ? $4 : 0.1) }' "$work/$1.out"
}

read -r connected alone <<<"$(dial alone)"
test "$connected" = "$clients"
report $? "$clients clients are served alone ($alone/s)"

"$h3load" -address "127.0.0.1:$QUIC_PORT" -connections "$((forged_rate * forged_seconds))" \
    -rate "$forged_rate" -connect-timeout "${forged_seconds}s" -forged -serve=false \
    -label forged >"$work/forged.out" 2>&1 &
forger_pid=$!
sleep 2

held="$(in_flight)"
echo "forged: $held handshakes in flight"
test "$held" -gt 0 && test "$held" -le "$forged_cap"
report $? "forged addresses hold no more than $forged_cap handshakes ($held)"

read -r connected beside <<<"$(dial beside)"
kill -0 "$forger_pid" 2>/dev/null
report $? "the forged dials went on throughout"
test "$connected" = "$clients"
report $? "$clients clients are served beside them ($beside/s, $alone/s alone)"
awk -v beside="$beside" -v alone="$alone" -v kept="$kept" \
    'BEGIN { exit !(beside >= alone * kept) }'
report $? "they keep at least $kept of their rate"

wait "$forger_pid"
forger_pid=""
grep -q "^forged: connected=0/" "$work/forged.out"
report $? "no forged address gets a connection"

if stop_hedge; then
    report 0 "hedge stops cleanly after the forged dials"
else
    failed=$((failed + 1))
fi

echo
echo "$passed passed, $failed failed"
if [ "$failed" -ne 0 ]; then exit 1; fi
