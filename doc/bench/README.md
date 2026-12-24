# Benchmarks

What hedge does under load, measured beside two servers people already know, on a
machine you can reproduce the numbers on.

```sh
./doc/bench/run.sh
```

That provisions everything, runs the matrix, and writes a results file into
[`results/`](results/). Read a published run before starting your own: it names
the machine it came off, and a number from a different machine is a different
number.

[`COMPARISON.md`](COMPARISON.md) reads the published run against Caddy and nginx on
both the numbers and the ergonomics.

## What is measured

One cell is one combination of protocol, body size, concurrency and server. Each
cell gets a freshly started server, five seconds of load, and reports six things:

| column | meaning |
| --- | --- |
| CPU us/req | user plus system time across every process and thread during the load, for each request served |
| req/s | completed responses per second |
| MiB/s | body bytes off the wire per second, not counting headers |
| p50 ms | the median request's whole life, connection reuse included |
| p99 ms | the 99th percentile of the same |
| peak RSS | `VmHWM` for the server, over that cell only, summed over its processes |

CPU per request comes first because the load generator shares the server's cores. A
request rate can be the generator's limit. What a server spent on a request is its
own.

The matrix is fixed:

- **Protocols**: HTTP/1.1 cleartext, HTTP/1.1 over TLS 1.3, HTTP/2 over TLS 1.3,
  HTTP/3 over QUIC.
- **Bodies**: 1 KiB, 64 KiB and 1 MiB of incompressible random bytes, from one
  content directory every server serves.
- **Concurrency**: 64 and 256 connections.
- **Servers**: hedge, [Caddy](https://caddyserver.com) 2.11.4, and the machine's own
  [nginx](https://nginx.org), whose version the results file names.

nginx runs its defaults with `sendfile` on, as its packaged configuration has it,
one worker per CPU as hedge does, and no limit on requests per connection, which
would otherwise close each one after 1000. It keeps no cache of open files. Without
an nginx on the machine its rows are left out.

Every server presents the same self-signed P-256 certificate for `localhost`,
serves the same files off the same directory, and binds its own ports on the
loopback interface. The load generator asks for no compression, and no
server is configured to compress, so the transfer columns compare like with
like. No server writes a request log or traces. hedge logs requests by
default, so results before December 23, 2026 include that work for hedge alone.

## Why the servers get restarted between cells

`VmHWM` is a high-water mark that never falls. A server left running across
cells would report the largest cell's peak in every row after it, and the
memory column would say nothing. So each cell starts its own server, warms it
for a second, measures for five, reads `/proc`, and stops it.

## How the load is generated

HTTP/1.1 and HTTP/2 cells use [`oha`](https://github.com/hatoo/oha) 1.16.0,
which holds a fixed connection count open for a fixed duration and reports
latency percentiles over every request. `-w` is set so that requests still in
flight when the clock runs out are waited for rather than aborted, because an
abort per connection at the end of every run is an artefact of the stopwatch
rather than anything the server did.

**HTTP/3 is measured differently, and its numbers are comparable only with each
other.** The released `oha` binary is not built with HTTP/3 support, so there is
no load generator on this machine that speaks it. The HTTP/3 cells instead use
curl, driven in parallel batches until the five seconds are spent. Three things
follow from that, and none of them are true of the other rows:

- curl multiplexes onto one QUIC connection, so the concurrency figure bounds
  concurrent streams rather than connections.
- Each batch is a separate curl process, so process startup is inside the
  measured time.
- curl is a transfer tool. It is not trying to saturate anything.

An HTTP/3 number in these tables is therefore a floor, not a throughput result.
It is enough to tell a working HTTP/3 implementation from a broken one and to
watch it change between revisions, and it is not enough to compare against the
HTTP/2 row above it.

## What is not measured

- **Anything but loopback.** No network, so no packet loss, no reordering, and a
  round trip near zero. QUIC's recovery machinery is doing nothing here, which
  flatters the HTTP/3 numbers in one direction and hides congestion control's
  contribution in the other.
- **Handshake cost.** Connections are held open, so a TLS handshake is amortised
  across every request on it. A workload of many short connections would look
  different, and worse for whichever server has the slower handshake.
- **Anything dynamic.** Static files off a warm page cache only. No proxying, no
  application handlers, no cache.
- **Correctness under load.** A cell that returns 200 fast is not a cell that
  returned the right bytes. [`test/interop`](../../test/interop/README.md) is
  where responses are compared byte for byte.
- **Long runs.** Five seconds per cell finds a throughput plateau. It does not
  find a leak, a fragmentation problem, or anything that needs an hour.
- **A quiet machine.** The load generator and the server share the same cores,
  which is why the CPU column is worth more than the request rate when the two
  disagree. The published run was taken on a desktop in use, and
  its entry in [`results/`](results/README.md) says what else was running.

## Reproducing

`run.sh` needs `gh` authenticated (to fetch the pinned tools), `openssl`,
`python3` and a curl built with HTTP/3, and an nginx built with HTTP/3 for its rows. It downloads `oha` 1.16.0 and Caddy
2.11.4 into `doc/bench/.tool/` on first use, and writes generated certificates,
content and configurations into `doc/bench/.work/`. Both directories are ignored
by git.

```sh
./doc/bench/run.sh --smoke   # one short cell per protocol, writes no results
./doc/bench/run.sh           # the full matrix, about 9 minutes
```

The matrix owns ports 18080 to 18082 and 18443 to 18445. It refuses to start if one
of them is busy rather than blaming the server for a port it did not open.

Set `HEDGE_BINARY` to measure a build from somewhere else, `NGINX` to name another
nginx, and pass `--servers hedge,nginx` to leave one out. Without `HEDGE_BINARY`, `run.sh`
uses the release build in `out/`, and builds one if there is none.

## Reading a failure

A cell reports one of three outcomes, and none of them is ever filled in with a
plausible number or quietly dropped.

- **Unmarked.** Every request offered was served.
- **Marked †.** Some were served and the rest were lost. The cell keeps its
  numbers, because a rate over what completed still says how far the server got,
  and the counts served and lost are listed at the bottom of the file. Replacing
  these with the word "failed" would hide the difference between a server that
  is behind and one that is dead.
- **"served nothing".** No request completed, so there is no rate to report.

Every marked cell is named at the bottom of the results file with what happened.

If a cell fails, the harness or the configuration is wrong, or the server is. All
three have happened.
