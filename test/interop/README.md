# Protocol interoperability

This harness runs the hedge binary against checked-in configurations and drives
it with real clients: `curl`, `openssl s_client`, `gnutls-cli`, a small WebSocket client
(`websocket.py`), and a raw socket for the legs no packaged client can express. Every leg is an assertion, and the
runner exits non-zero naming any that failed.

```sh
mach build .
./test/interop/run.sh
```

Set `HEDGE_BINARY` to run a different build. The fixture private keys are test
material only.

## Configurations

`hedge.toml` binds five listeners:

| listener | address | protocols | notes |
| --- | --- | --- | --- |
| `cleartext` | 127.0.0.1:9080 | http/1.1, h2 | HTTP/2 by prior knowledge |
| `secure` | 127.0.0.1:9443 | http/1.1, h2 | TLS with three SNI identities |
| `quic` | 127.0.0.1:9443/udp | h3 | QUIC with the same public identity policy |
| `proxied` | 127.0.0.1:9081 | http/1.1, h2 | PROXY protocol required from 127.0.0.1 |
| `h2only` | 127.0.0.1:9082 | h2 | refuses anything that is not the preface |

`no-default.toml` binds one TLS listener whose policy has a single named
identity and no default, so an unmatched server name is refused rather than
served somebody else's certificate.

`compress.toml` serves `api.example.com` over TLS and QUIC from a fixed response, files,
the origin and the cache, each compressed for a client that takes gzip.

`shutdown.toml` binds one cleartext listener with a 300ms drain deadline, short
enough that a shutdown with a peer still holding a request open reaches the
deadline within the life of a test.

`cache-disabled.toml` and `cache-enabled.toml` differ only in cache activation.
The runner observes the disabled process through `/proc`: it has one thread per serving worker and one for the supervisor, no
timer descriptor, no descriptor for the configured cache root, and no cache
arena in its virtual memory footprint.

`telemetry.toml` binds separate public and administration listeners. The
administration credential comes from the environment, and logs, metrics, and
W3C trace processing are enabled together.

## What the matrix covers

Serving:

- cleartext HTTP/1.1
- cleartext HTTP/2 by prior knowledge, with and without a request body
- TLS with ALPN selecting `http/1.1` and `h2`
- QUIC with TLS ALPN selecting `h3`
- request bodies of 100000 bytes over HTTP/1.1 and HTTP/2, both over TLS
- a request body of 100000 bytes over HTTP/3
- a 156000-byte response over HTTP/1.1 and HTTP/2, compared byte for byte, which
  is what exercises multi-frame DATA, HTTP/2 flow control, and the record layer
  under a response larger than any single buffer
- the same 156000-byte response over HTTP/3, compared byte for byte
- six requests multiplexed on one HTTP/2 connection, two of them large
- twenty requests on one HTTP/1.1 connection

Compression, each over HTTP/1.1, HTTP/2 and HTTP/3:

- a fixed, a static, a proxied and a cached response decode to what a client without
  gzip gets, byte for byte
- each of three server-sent events can be decoded when the origin sends it
- a response that broke off at the origin fails, and its body is not a whole gzip member
- a short response, a range and a file with a `.gz` sibling are left as they are
- HEAD, and a revalidation with the entity tag of the compressed form

Credential selection:

- SNI selecting an exact identity (`alt.example.com`)
- SNI falling back to a wildcard identity (`*.example.com`)
- a server name with no matching identity and no default, refused with
  `unrecognized_name`

Session resumption:

- OpenSSL receives and resumes a TLS 1.3 session ticket
- a second presentation of the same ticket under `single_use` falls back to a
  full handshake

Refusals, each of which must fail the way policy says rather than falling
through to a default:

- a TLS 1.2 client against a TLS 1.3 listener: `protocol_version` (70)
- a client offering only `h3` over TLS on TCP: `no_application_protocol` (120)
- an HTTP/1 request to an HTTP/2-only listener: closed with no response
- a required PROXY header that never arrives: closed with no response
- a malformed PROXY header: closed with no response, and the address it asserted
  is never used
- a request target with a broken percent escape in the path or the query
  (`/hel%ZZlo`, `?q=%ZZ`, `?q=%4`), over cleartext HTTP/1.1 and HTTP/2 and over TLS
  with HTTP/1.1, HTTP/2 and HTTP/3: 400. Over HTTP/1.1 the 400 carries
  `Connection: close`, a request pipelined behind it is never answered, and the
  server closes the connection

Shutdown, asserted through the process exit status, which is the only place the
outcome is visible to whoever supervises hedge:

- a stop with nothing in flight drains and exits 0
- a stop with a peer mid-request reaches the drain deadline, cancels the
  exchange, and exits 75 naming how many were abandoned

Composition and optional resources:

- the production binary serves through the same composition module used by the
  runtime suite
- disabling cache leaves the configured route live without allocating the cache
  arena or opening a cache file, timer, or worker
- a service-changing reload leaves an in-flight connection on its old handler,
  then publishes and reclaims twelve successive service generations
- the public listener cannot reach administration endpoints
- wrong administration credentials return 401 with a bearer challenge
- an authenticated administration client reaches readiness and live metrics
- an incoming W3C trace ID reaches the access log before the shutdown flush

The PROXY protocol legs also cover the positive direction: a trusted v1 header
followed by an HTTP/1 request is served, and a trusted header followed by the
HTTP/2 preface selects HTTP/2.

## Qualification for this revision

The runner records the exact passing leg count for each qualification run on
linux-x86_64 against:

- curl 8.21.0 (libcurl/8.21.0, OpenSSL/3.6.3, nghttp2/1.70.0,
  ngtcp2/1.25.0, nghttp3/1.18.0)
- OpenSSL 3.6.3
- GnuTLS 3.8.13

The in-process suites cover what this harness cannot express as a client
command: `mach test .` for the selection, prologue, credential, PROXY, TLS
policy, session and shutdown-ordering rules, and `mach test test/runtime` for
the shared production composition, PROXY decoding and peer propagation over
real sockets, the drain deadline against a stuck handler and a slow peer, the
two-stage HTTP/2 GOAWAY, and a superseded generation draining while its
replacement serves.

## What this does not cover
- Browser interoperability. This machine has no browser harness, so the ALPN and
  certificate paths are exercised only through the clients above.
- TLS 1.2. hedge configures its listeners for TLS 1.3 only, and the matrix
  asserts that a TLS 1.2 client is refused rather than served.
- Concurrency beyond one client at a time. Every leg runs against an idle server.
