# live acme conformance

These tests drive a real ACME authority. Nothing here is a fixture: pebble
issues the certificates, and it validates them by connecting to the listener
the test starts.

```text
test/acme/harness/start.sh
mach test test/acme --profile debug --threads 1
mach test test/acme --profile release --threads 1
test/acme/harness/start.sh.stop
```

`--threads 1` is required. Pebble validates HTTP-01 and TLS-ALPN-01 on fixed ports
5002 and 5001, so only one test at a time can own the listener that answers a
challenge.

The harness runs pebble's challenge test server with its own HTTP-01 and
TLS-ALPN-01 responders disabled and with AAAA answers turned off, so the
authority resolves every name to loopback IPv4 and the only process that can
answer a validation is Hedge. These flags are load bearing and are commented
as such in `start.sh`.

Pebble picks between its `default` (90-day) and `shortlived` (6-day)
certificate profile when an order names neither, so the issued lifetime varies
between runs. A test that compares a renewal lead against the issued lifetime
is a coin toss, and it presents as flakiness rather than as a configuration
problem. A lead is also held to a part of the lifetime, so a long one brings no
renewal about. A test that wants one polls the manager at the end of the
certificate's life instead, as `outlive` does.

`harness/by-name.sh` runs the built hedge itself, against an authority that it knows
only by name and reaches over HTTPS, first with a name server that never answers. It
needs no stack started and says at its head how it is run.
