# Changelog

## [Unreleased]

## [0.38.3] - 2026-12-29

### Fixed

- A certificate authority with more than eight addresses is reached. It failed as if it had no address (briar-systems/mach-fetch#62).

### Dependencies

- mach-fetch `^0.9.5`. Applications that pin mach-fetch must refresh their pin too.

## [0.38.2] - 2026-12-28

### Dependencies

- mach-tls `^0.21.5` (briar-systems/mach-tls#216). The checks of a client's and a server's Finished message, and of the binder a client sends to resume a session, now keep the expected value secret until it is compared. No leak was observed. Applications that pin mach-tls must refresh their pin too.

## [0.38.1] - 2026-12-28

### Fixed

- The task thread releases its outbound loop on shutdown (#706) and when an empty trust store prevents startup (#708). On Linux, each task thread left two file descriptors open, which added up when a process started and stopped supervisors repeatedly.
- The ACME discovery and cache worker tests close their I/O runtimes before destroying them (#707).

### Dependencies

- mach-fetch `^0.9.2` (#706, #708). Applications that pin mach-fetch must refresh their pin too.

## [0.38.0] - 2026-12-26

### Changed

- **Breaking: `telemetry.log_queue_bytes` replaces `log_queue_depth` (#699).** A queued log record takes its own length, where it took 8 KiB whatever its length. The default of 2 MiB loses no records where 4 MiB of slots lost up to 1%. A configuration that sets `log_queue_depth` has to change: 256 records of 8 KiB were 2 MiB.
- `telemetry.log_record_bytes` may be as high as `log_queue_bytes` has room for (#699). It was limited to 8192.

### Dependencies

- mach-std `^11.16.0`.

## [0.37.0] - 2026-12-26

### Added

- A service may limit how long a whole request takes with `total_ms`, and how slowly a client may send a body or take an answer with `min_body_bytes_per_second` and `min_response_bytes_per_second` (#675). None is set by default. A client's speed is judged only by the time in which hedge waited for it. See [Request timeouts](doc/CONFIGURATION.md#request-timeouts).
- `hedge.config.file`, part of host contract 4.0, reads a configuration file and all it includes, so a program that embeds hedge reads its configuration as the `hedge` binary does (#688).
- `TunnelOwner.look`, part of host contract 4.0, tells hedge when bytes that an owner sends on last moved (#680). It may be left out. See [Upgrades](doc/HOSTING.md#upgrades).
- `hedge_requests_closed_memory_total` counts the requests ended for the memory of others, and the `memory_exhausted` record names them as `closed_requests` (#674). The minimum `telemetry.metric_series` is now 54.

### Changed

- When memory runs low and closing the connections that only wait doesn't free enough, the requests whose clients are the slowest are ended to make room for new clients (#674). Slow is judged against the other clients, and only by the time in which hedge waited for the client. With room to spare nobody is closed for being slow. See [Connection memory](doc/CONFIGURATION.md#connection-memory).
- **The cache stores a response whatever its fields, its target and its `Vary` are (#672).** One with more than 32 fields, 4 KiB of them, a target over 512 bytes, or a `Vary` of more than 8 names was served without being stored, and nothing said so. An entry now takes what its own fields need, a few hundred bytes for most, where it took 9 KiB. That is part of `cache.memory_bytes`, so a cache that is mostly on disk needs some. See [Caching](doc/CONFIGURATION.md#caching).
- **Over HTTP/1.1, trailers may be as many and as long as a head's fields (#672).** A message could have 16 of them, of 8 KiB together. A head and its trailers share `max_header_bytes`, or `max_response_header_bytes` for an upstream's answer. Over HTTP/2 and HTTP/3 a message may have 32 trailers, of 4 KiB together. See [Proxied trailers](doc/CONFIGURATION.md#proxied-trailers).
- A `static` service serves a file however deep it is and however long its path (#672). More than 64 directories, or a path over 1023 bytes, was answered 414, and a `not_found` page with such a path was left out.
- **A secret may be of any length, and so may a grant's name and a setting's key (#672).** They were limited to 4 KiB, 64 and 128 bytes.
- **Hosted code may register any number of tasks, snapshot slots, health checks and metric series, and log any number of fields (#672).** An application had 64 series and 4 checks, a process 16 tasks, and a series 8 labels and 15 buckets. `telemetry.metric_series` is the one limit left.
- **Metrics take about 1.8 MB less memory for each worker (#672).** Room for every series was held from the start, once for each worker. A series now takes memory when it is registered.
- `telemetry.log_queue_depth` and `telemetry.metric_series` may be as high as there is memory for, and a managed certificate's id may have 255 characters (#672). They were limited to 65536, 1048576 and 48.
- A bearer token for the administration endpoints may be of any length (#672). One over 1017 bytes never matched.
- **A process runs a worker for every CPU it may use, past 256 as well (#672).** On a larger machine hedge ran 256 and said nothing. `server.workers` takes up to 65536.
- `accept_depth`, `call_memory_bytes`, a service's `memory_bytes`, a configuration's length and how deep its includes go are no longer limited (#672). They were limited to 64, 256 MiB, 16 MiB and 16.
- `max_concurrent_streams` and `max_pipeline_depth` may be as high as a connection's memory funds (#672). They were limited to 1024 and 2. Over HTTP/3 a connection has at most 1018 requests, which is what the QUIC library has room for.
- `server.limits.max_target_bytes` is how long a request's target may be, 8192 as before (#672). A route, a method, the extensions of a chunk and `admin.max_response_bytes` have no fixed limits of their own any more. They were 8192, 32, 4096 and 8192 bytes.
- An HTTP/3 connection has up to an eighth of its memory on its way to the client at once, 2 MiB by default, and takes in up to a 16th (#672). Both were at most 1 MiB for all of its requests together, however much memory it was given. The QUIC library's own limits are about 8 MiB, and 512 KiB for each request.
- With QUIC, a worker takes the memory for datagrams it hands to other workers, about 1.6 MB, when it first hands one over (#672). Every worker held it from the start.
- **Breaking: host contract 4.0 (#672).** The constants for what hosted code was limited to are gone, and with them the limits. See [Moving from version 3](doc/HOSTING.md#moving-from-version-3).
- A worker stores as many responses at once, and reads as many off the disk, as its memory allows (#672). It was limited to 16 of each, and the process to 64.

### Dependencies

- mach-std `^11.15.1` and mach-quic `^0.35.2`. On macOS a connection that is accepted now has the blocking mode it was asked for (briar-systems/mach-std#1433).

### Fixed

- A tunnel is no longer cut at `tunnel_ms` while its client or its upstream still takes bytes (#680). hedge counted only the bytes it read and the writes that ended, so a WebSocket whose client reads slowly could be cut in the middle of a large message.
- `include` works in the `hedge` binary, at start and at a reload (#688). A configuration that had one was refused. A relative path starts at the directory of the file that names it, and a file that cannot be read is named with the reason.
- With metrics on, the handoff's series no longer take memory that grows with the square of the workers (#689). Every worker held one for every other, about 118 MB at 768 workers. `hedge_handoff_served_total{worker}` and `hedge_handoff_kept_total` keep their names and meaning, and are now read from the workers' own counts at each scrape.
- The cache never answers a request with an entry another request selected, after the origin validated that entry (#672). It did where the origin kept `Vary` itself from being stored, with `no-cache="vary"`, `private="vary"` or by naming it in `Connection`.
- A connection that opened just before its certificate was renewed with a longer chain gets through its handshake (#690). It failed, once for each such connection. A connection is now served the certificate that was current when it opened, and a further renewal waits for its handshake to be over.
- An HTTP/2 answer is ended when its last byte uses up the client's window (#679). hedge waited for more of a window that the end doesn't need, so a client that granted just the length of the answer waited until the request timed out. The same held for trailers, and for a request's body sent to an HTTP/2 upstream.
- A route path with more than 8 parameters answers its requests (#672). Every one of them failed with a 500, and a path with more than 16 was refused as not valid.
- What a hosted application says of a failed start, reload or stop is printed whole (#672). It was cut at 127 bytes.
- A proxied request always tells its upstream who asked for what. `Forwarded` was left out where it was longer than 255 bytes, as it is with a long host name (#672).

## [0.36.0] - 2026-12-26

### Added

- A service may set its own `request_ms`, and 0 for none, for event streams and calls that are silent for long (#669). See [Request timeouts](doc/CONFIGURATION.md#request-timeouts).
- A service may set its own `max_body_bytes`, higher or lower than the server's, and 0 for none (#670). The limit is applied once the route is known, so a request that declares a longer body and matches no route is answered 404, not 413.
- **WebSockets open over HTTP/2 and HTTP/3 (#660).** A client may ask for one with an extended `CONNECT` (RFC 8441, RFC 9220), which hedge now says it takes. A `proxy` service asks its upstream for an ordinary HTTP/1.1 upgrade, so nothing changes for the upstream, and there is nothing to configure. Each WebSocket is one stream among the connection's others, and a slow one holds up no other. Timeouts, drains, metrics and memory limits hold as they do over HTTP/1.1. See [WebSockets](doc/CONFIGURATION.md#websockets).
- Host contract 2.2: `call.tunnel` works for an extended `CONNECT` on HTTP/2 and HTTP/3, with the same `TunnelOwner` (#660). See [Upgrades](doc/HOSTING.md#upgrades).
- **A `proxy` service can speak HTTP/2 to its upstreams, which gRPC servers need (#657).** Set `upstream_protocol = "h2"` on it. It is cleartext HTTP/2 with prior knowledge. Requests share a connection up to as many as the upstream takes at once, and one the upstream says it never looked at is sent again, a POST as well. See [HTTP/2 upstreams](doc/CONFIGURATION.md#http2-upstreams).
- Trailers pass through a `proxy` service both ways, between any two versions (#658). They were dropped, and `TE: trailers` with them. See [Proxied trailers](doc/CONFIGURATION.md#proxied-trailers).
- A `proxy` service goes on sending the request's body while it relays the answer, so calls where both sides stream work, such as bidirectional gRPC (#659). The rest of the body was dropped once the upstream had begun to answer. See [Proxied request bodies](doc/CONFIGURATION.md#proxied-request-bodies).

### Changed

- **`request_ms` is how long a request may stand still, no longer how long it may take (#669).** Any answer that took longer than 30 seconds was cut in the middle, a plain download included, and so were uploads and streams. The time now starts again whenever some of the request's body arrives or its client takes some of the answer, over HTTP/1.1, HTTP/2 and HTTP/3. `write_ms` works the same way, so a slow client that keeps taking is not closed for it. One that stops is still cut. See [Request timeouts](doc/CONFIGURATION.md#request-timeouts).
- **Breaking: host contract 3.0 (#669).** `call.deadline` moves with the request and answers `false` where a service has no time limit, and the exchange's scope carries no deadline. It is cancelled when the time runs out. See [Moving from version 2](doc/HOSTING.md#moving-from-version-2).
- A client that stops in the middle of an upload to a `proxy` service is answered 408 after `request_ms`. It was half of the time the request had left (#669).
- HTTP/3 costs less to send: 14 to 19% fewer instructions for files of 64 KB and 1 MB (#661). A packet is now built and encrypted in the buffer it leaves from.
- A proxied request that found no upstream to connect to is tried again whatever its method, while no more than 8 KiB of its body has been read (#657).
- A connection to an upstream is kept after an answer without a body, such as a 204 or a 304. It was closed (#657).
- A request whose target names a host, `GET http://example.com/a HTTP/1.1`, reaches its upstream as `/a` with the upstream's own `Host`. The whole target was passed on (#657).
- A POST, PUT or PATCH without a stated length reaches its upstream as soon as its head is there. hedge waited for the first of the body (#657).
- **A configuration may have as many listeners, TLS policies, identities, hosts, names, routes, services, budgets, trusted proxies, secrets, applications and managed certificates as there is memory for, and values of any length (#662).** They were limited to 16 listeners, 64 hosts with 16 names each, 64 routes and 32 services, among others, and a value to 255 bytes. A document may have 16 MiB instead of 64 KiB. A small configuration takes less memory than before, and a reload gives back all that the old one had.
- **A certificate chain, a `client_trust` file and a key file may be of any length (#672).** A chain could have 4 certificates in a file of 8 KiB, `client_trust` 4 authorities, and a key file 4 KiB. A handshake with an ordinary chain now holds 4 to 8 KiB for what it sends, where it held 16 KiB.
- **A managed certificate covers as many names as it lists, and the authority sets the limit (#667).** It was limited to 8. The memory that only an issuance uses, about 350 KB for each certificate, is now held during an issuance and given back after it. `directory` and `contact` may be of any length, and `storage` up to what a path can hold.
- A name listed twice in one managed certificate is refused at load (#667). Every order for such a certificate failed.
- A certificate, key or `client_trust` file that cannot be used is named in the diagnostic, with what is wrong with it (#672). hedge only said that the TLS policy could not be published.
- **Breaking for a program that embeds hedge:** `service.MAX_APPLICATIONS` is gone (#662). A registry holds as many applications as the storage it is given.

### Fixed

- **A managed certificate is issued again after a request to the authority failed (#667).** After a failed one, every later attempt failed too until hedge was started again, so a certificate could run out.
- A renewed certificate that cannot be saved no longer replaces the one in use (#667).
- Two listeners on port 0 of one address are no longer refused (#684). The host gives each a port of its own.
- The cache compares every line of a request field that `Vary` names (#682). It looked at the first alone, so a client that sends the field on several lines could be served what was made for another.
- **HTTP/3 works with a certificate chain of about 4 KB or more (briar-systems/mach-quic#365).** The handshake of such a listener never completed and nothing was logged, so clients fell back to HTTP/2. A handshake also gets through the loss of any one of its packets, and one that fails is closed with its reason instead of timing out.
- **A certificate that lives for less than `renew_before` is no longer renewed without end (briar-systems/mach-acme#159).** Each new one was due the moment it was issued, until the authority's rate limit stopped it. With the default of 30 days that was every certificate for less than that.
- A client that has shown nothing yet can no longer have a TLS handshake keep a message that is not due (briar-systems/mach-tls#212).
- **An HTTP/2 connection no longer fails with `COMPRESSION_ERROR` once its client has sent more than 64 different short fields (#656).** hedge kept 64 entries of the client's field table where HTTP/2 allows up to 128 in the size hedge states. gRPC clients that set deadlines ran into it.
- HTTP/3 connections that a reload superseded are closed at the end of its drain, as connections over TCP are. They stayed for as long as their clients kept them (#660).
- An idle upstream connection is closed once `upstream_idle_ms` has passed. With a value below `request_ms` it could stay open longer when the worker had nothing else to do (#657).
- **A `proxy` service may name any number of upstreams (#655).** Past 16, or with an address over 63 characters, it was refused with nothing to say why.

## [0.35.2] - 2026-12-26

### Fixed

- With an Ed25519 certificate, each TLS handshake left the secret nonce of its signature on the stack, where whoever can read the server's memory can work out the certificate's private key (briar-systems/mach-crypto#247). mach-crypto 0.31.4 wipes it. Certificates with ECDSA and RSA keys are not affected.

## [0.35.1] - 2026-12-26

### Added

- The log says why a proxied request failed (#648). Every try at an upstream that fails is a record with `code = "upstream_failed"`, the service, the upstream's address, the reason, and whether the request was tried again. See [Failing upstreams](doc/CONFIGURATION.md#failing-upstreams).

### Fixed

- A request is tried again when the host refuses to open a connection to its upstream at once, as it is when the connection fails later (#648).

## [0.35.0] - 2026-12-26

### Added

- **A `proxy` service passes WebSockets on (#642).** A client's request to open one over HTTP/1.1, in cleartext or over TLS, reaches the upstream with its upgrade, and once the upstream agrees hedge relays the two connections until both have ended. They were answered as ordinary requests before. There is nothing to configure. `server.timeouts.tunnel_ms` and `drain_ms` apply to them, and the `hedge_tunnels_*` metrics count them. See [WebSockets](doc/CONFIGURATION.md#websockets).
- **A service can compress its responses with gzip as it sends them (#643).** `compress = true` turns it on for a service of any kind, with `compress_types` and `compress_min_bytes` to choose what is compressed. A response that is produced bit by bit, such as server-sent events, still arrives as it is produced. It is off by default, because it costs CPU and because compressing a response that holds a secret beside something an attacker chose can leak the secret (BREACH). [Compression](doc/CONFIGURATION.md#compression) says when not to use it.
- Host contract 2.1: `TunnelOwner.release` tells an owner when hedge is done with its tunnel, for state that is not in the request's arena. It may be left out (#642).

### Fixed

- A request that asks to upgrade is never answered from the cache (#642).
- **A few failed requests no longer take a service's only upstream out for everyone (#647).** After 5 failures in a row a worker answered 502 for 5 seconds without trying the upstream, so one page of an application that timed out could take the whole site down. An upstream is now only left out while another one can serve instead.
- **A proxy no longer answers 503 when more than 8 requests are in flight on a worker (#644).** Each worker had 8 places for upstream connections and refused every request past them, so on a host with 16 CPUs a slow upstream saw at most 128 requests at a time. Connections are now opened as requests need them, up to what the host's memory and open files allow. A route also stopped at 256 requests in flight on a worker and an upstream at 64, which is gone too. A budget's `concurrency` remains the way to set a limit.
- A turn of a worker costs what the upstream connections that moved cost, and not what all of them would (#644).
- A connection that could not send a file straight from disk no longer keeps the later ones in its place from doing so (briar-systems/mach-http#326).

## [0.34.4] - 2026-12-25

### Fixed

- **A `/**` route may be written before the other routes of its host (#638).** The configuration was refused with "route is shadowed by an earlier route", though the most specific path wins whatever the order. Two routes of one host with the same path are still refused.

## [0.34.3] - 2026-12-25

### Fixed

- **A graceful stop or a reload no longer cuts off responses that clients are still reading (#634, #635).** An HTTP/2 client that sends window updates while it reads, as most do, was reset and lost what was still on its way: about half of a slow 6 MB download. Over HTTP/3 every client lost the end, up to 0.5 MB. HTTP/2 connections now linger as HTTP/1.1 ones do, and HTTP/3 connections close once the client has acknowledged everything and has had up to `server.timeouts.linger_ms` to read it.
- **A graceful stop closes a client that is leaving or has only just connected (#633).** An HTTP/2 or HTTP/3 client that had sent a GOAWAY, or had not sent its preface or settings yet, held the stop for all of `drain_ms`, and over HTTP/2 the process exited 70 or 75. A client's GOAWAY over HTTP/2 also has the connection closed once its requests are done, and not only when it goes idle.
- A client that sends slowly while its connection closes is no longer cut off after `server.timeouts.linger_ms`. That is now the time without anything from the client, and `keep_alive_ms` bounds the whole (#634).

## [0.34.2] - 2026-12-25

### Fixed

- **A client can no longer hold a closed connection open for ever (#630).** After its last response over HTTP/1.1 hedge waits up to `server.timeouts.linger_ms` for the client to close, and it then never closed the connection itself. Such a client also held a graceful stop for all of `drain_ms`, and the process exited 75.
- **The cache holds what its configuration says (#628).** `cache.entries` stopped at 128 whatever was configured, and it is now used as given. The default of 256 also takes effect for the first time. `memory_bytes`, `disk_bytes` and `entries` were divided between the workers, so on a host with many CPUs a response well below `max_entry_bytes` was not stored, and one worker's share evicted while the rest stood empty. Every entry may now use all of each budget.
- A server with more than 64 workers starts with the cache enabled. It stopped with "cache could not be constructed" (#628).
- Making room in memory no longer evicts entries on disk, nor the other way round, and an entry that is being sent is no longer evicted, which freed nothing (#628).

### Changed

- **Workers no longer wait for each other while the cache moves or copies bodies (#292).** Bodies in memory are kept in 1 KiB pieces that never move, so freeing one moves nothing and a hit is read without a lock. A body counts against `memory_bytes` as its length rounded up to the next KiB.
- A cache lookup goes to its entry directly. It compared the key with every entry of its shard.

## [0.34.1] - 2026-12-25

### Fixed

- On Windows an upstream that cannot be reached at all, such as an IPv6 address where there is no IPv6, fails at once. It took until the connect timeout. mach-std `^11.12.1` has the fix.

### Changed

- The client that asks a certificate authority for certificates resumes TLS with the tickets it is given, through mach-fetch `^0.6.2`.

## [0.34.0] - 2026-12-25

### Changed

- **Breaking:** http `^0.33.0`, fetch `^0.6.0` and acme `^0.22.0` are required, so an application that also depends on them moves with it. HTTP/2 and HTTP/3 now keep their streams in one shared table.

### Fixed

- An HTTP/1.1 connection that closed at its header timeout while it waited for memory is counted as shed for memory, also when an answer was written since. It could count as a slow client.

## [0.33.2] - 2026-12-25

### Fixed

- **A body without a stated length no longer costs an HTTP/1.1 client its connection (#623).** An application's body, and one an upstream sent chunked, went out with neither a `Content-Length` nor chunking, so only the close ended it. hedge now states the length where it is known and sends the rest chunked.

## [0.33.1] - 2026-12-25

### Changed

- An HTTP/3 request holds 8 KiB less, so a connection that may hold 2 MiB offers 11 at once, which was 9, and `connection_memory_bytes` may be as low as 940 KiB with the default limits (#599).
- An upload takes about half the CPU over HTTP/1.1 and HTTP/3, and a fifth less over HTTP/2 (#599, #620, and mach-tls 0.21.2).

### Fixed

- **A request body that its service does not read no longer keeps a worker busy (#620).** One client that uploaded to an upstream which stopped reading took a whole core, or two over HTTP/3, until `request_ms` ended it.
- A service that asks to close the connection after its request no longer ends the client's other requests over HTTP/3 (#599). The connection takes no more and closes when they are done.
- A request's trailers reach its service over HTTP/2, as they did over HTTP/3 (#599).
- A service that answers without reading a body it asked for no longer fails the client's whole HTTP/2 connection (#599). The rest of the body is dropped.
- The 500 for a service that failed says it has no content (#599). An HTTP/1.1 client had to wait for its connection to close to see that, and lost the connection.
- `BODY_CLOSE` closes the connection behind the response on every protocol, whether or not the request had a body (#599). Over HTTP/1.1 it did nothing for a request without one, and the client is told with `Connection: close`.

## [0.33.0] - 2026-12-25

### Added

- Responses over TLS tell clients with `alt-svc` when their name is served over HTTP/3 too, so a browser moves to it (#612). Nothing said so before, and a site stayed on HTTP/2 unless its operator added the field. A QUIC listener's `advertise_port` is for a port forward, and `advertise = false` turns it off.

### Changed

- **Breaking:** hosted code that sends requests gets mach-fetch 0.5, which speaks HTTP/2 and HTTP/3, follows redirects and retries when asked to, tries every address of a host and goes through a proxy. Its changelog says what moved.
- **Breaking:** `acme.manager.attach_driver` takes how names become addresses, a `client.Addresses`.

### Fixed

- Certificates are renewed when their authority's address changes (#614). It was looked up once, at startup, and a server that had been up for a while could not reach an authority that had moved. Every address is tried now, over IPv6 too.
- Hedge starts without DNS (#614). It refused a configuration whose authority it could not look up at that moment.

### Removed

- **Breaking:** `hedge.http.date` and `hedge.http.retry_after`, which are `http.core.date` and `http.core.retry_after` in mach-http.

## [0.32.0] - 2026-12-25

### Changed

- **Breaking:** the host contract is version 2.0 (#503). Hedge had an HTTP client of its own, and one is enough: it uses mach-fetch's, and so does hosted code. An application that sends requests depends on mach-fetch and imports `fetch.client` where it imported `hedge.outbound`. The names are the same, and it gains streamed responses. What wakes a handler is std's `std.io.wake` where it was `hedge.wake`, and `wake` and `post` answer an `err` where they answered a `bool`. `doc/HOSTING.md` has a table of what moved.
- **Breaking:** `hedge.clock` no longer has `to_ns` and `from_ns`, which are `instant_to_nsec` and `instant_from_nsec` of `std.chrono.time` (#503).

### Removed

- **Breaking:** `hedge.outbound`, `hedge.wake` and `hedge.operation` (#503).

## [0.31.1] - 2026-12-25

### Added

- When memory runs low, connections that only wait for their clients are closed to make room for new ones, the longest waiting first (#606). New connections were refused while idle ones kept their memory, so one client could keep everybody else out by opening connections and leaving them. `hedge_connections_closed_memory_total` counts them.

### Changed

- `telemetry.metric_series` must be at least 53, which was 52 (#606). The default of 1024 is unaffected.

## [0.31.0] - 2026-12-25

### Added

- `server.limits.max_response_header_bytes` and `max_response_header_count` say how long a response's head may be, 32768 bytes and 128 fields by default (#597). A head past one is answered with 502, and the log has an error with `code = "response_head_refused"` that names the limit.

### Changed

- **Breaking:** nothing fixed bounds how many connections hedge holds (#603). It grows with demand, and refuses new connections only when the machine or its container is nearly out of memory.
  - `server.limits.max_connections_per_peer` is absent by default and was 100, which every client behind one proxy or NAT shared. A public server that relied on it sets it.
  - `server.limits.memory_bytes` is absent by default and was about 228 MiB for each worker. Where it is set it is now the most all workers' connections hold together, and was each worker's. A configuration that sets it multiplies it by the number of workers to keep what it had. A reload may change it.
  - Without `memory_bytes`, `connection_memory_bytes` is 16 MiB by default, whatever `max_connections` says.
- A response's head has the same limits over HTTP/1.1, HTTP/2 and HTTP/3, and takes more memory than most need only when it is long (#597). An HTTP/1.1 request holds 12 KiB less.
- **Breaking:** `connection_memory_bytes` must fund a request with the longest head allowed and a response with the longest one (#597). With the default limits that takes 523 KiB, and 956 KiB where a listener serves QUIC, which was 397 KiB and 885. A configuration below that no longer loads. A connection that may hold 2 MiB offers 9 HTTP/3 requests, which was 10.
- A worker reads its memory counters where they are for each report, and no longer copies its whole pool's on every turn of its loop (#594).

### Fixed

- A response with a long head reaches the client over every version (#597). One of more than 4 KiB or 32 fields was answered with 502 over HTTP/2 and HTTP/3, and one of more than 8 KiB in a field, 16 KiB or 32 fields over HTTP/1.1 as well, though the upstream had answered.

### Dependencies

- mach-std `^11.11.0`, mach-http `^0.32.0` and mach-acme `^0.21.0`.

## [0.30.1] - 2026-12-24

### Changed

- The access log costs 3 to 4 µs of CPU a request and cost about 9 (#590). Its writer lets the records of a busy server gather for about half a millisecond and writes them together, where it was woken for nearly every one. A record that comes alone is written at once.
- `telemetry.log_queue_depth` is 512 by default and was 256 (#590), which takes about 2 MiB more once the log has been used. A server at the most requests it can answer lost 1% to 2% of its access log to a full queue, and loses up to 0.2%.
- A request's header fields are read once as they come in and once as they go out, and no longer by every layer between (briar-systems/mach-http#288).

### Dependencies

- mach-std `^11.9.0` and mach-http `^0.30.4`.

## [0.30.0] - 2026-12-24

### Added

- `telemetry.log_format = "json"` writes each log record as a JSON object on one line, with typed values and a lowercase `level`, so a log platform reads each record's severity (#479). `logfmt` stays the default.

### Changed

- A log record longer than `log_record_bytes` is cut to the leading fields that fit and ends with `truncated` set to true, in either format. It was left out of the log. `target` is now the last field of a request's record, so a long one costs no other field (#479).
- The log goes to standard output, where it went to standard error (#478). Container platforms show standard error as errors, so every request logged looked like one. `telemetry.log_stream = "stderr"` keeps the old stream. Diagnostics outside the log, such as a refused configuration, still go to standard error.
- A response over TLS takes hedge less CPU time: about 17% less for a 1 KiB file and 22% less for a 1 MiB one, kernel included, with 64 connections (#585). A connection's records are found in a few instructions and once per step, `mach-tls` 0.21 encrypts a response from where it is and no longer searches every connection's buffers on each read and write, and `mach-http` 0.30.3 checks field bytes a word at a time.
- The TLS lane of a connection's memory is 103 KiB, where it was 120, since a write no longer needs a second buffer (#585). `connection_memory_bytes` funds a request with the longest head allowed from 397 KiB, which was 414. A QUIC listener still takes 885.
- `mach-quic` moves to `^0.34.0`. A packet that follows a client's bare acknowledgement is no longer acknowledged at once, so fewer packets carry nothing else.

## [0.29.0] - 2026-12-24

### Changed

- `server.limits.max_header_bytes` and `max_header_count` hold for every protocol (#576). HTTP/2 and HTTP/3 took a request head of up to 4 KiB and 32 or 40 fields whatever was configured, so a client with large cookies was served over HTTP/1.1 alone, and one HTTP/1.1 field could not be longer than 4 KiB. A head may now be as long as the limits say, 32 KiB and 128 fields by default.
- A request over HTTP/2 or HTTP/3 whose head is past a limit is answered with 431, 414 for its target or 400 for its method, and the connection stays open (#576). It was reset, and could end the connection.
- `connection_memory_bytes` must fund a request with the longest head allowed (#576). With the default limits that takes 414 KiB, and 885 KiB where a listener serves QUIC, which was 832 KiB. A configuration below that no longer loads. A connection that may hold 2 MiB offers about 34 HTTP/2 streams, which was 42.
- `mach-http` moves to `^0.30.2`. An HTTP/1.1 request of too many fields is answered with 431, which was 400.

### Fixed

- A proxied request may have as many fields and as long a head as the limits allow (#576). One of more than about 60 fields or 16 KiB was answered with 502, and counted as a failure of its upstream, which could take a healthy upstream out of service.

## [0.28.2] - 2026-12-24

### Security

- The trailers of an HTTP/2 request could overwrite its path and header fields while it was being served. A client could have a proxied request routed by one path and sent upstream with another, and a service that read the request after its body began could see other fields than it was routed by. A request now stays as it arrived until it is done. Every version that serves HTTP/2 is affected. A listener that offers only `http/1.1` or `h3` is not.

### Changed

- `mach-http` moves to `^0.30.0` and `mach-acme` to `^0.20.0`. An HTTP/1.1 or HTTP/3 request holds one buffer less.

### Fixed

- A TRACE request with a body is answered with 400 (#561). HTTP/1.1 closed the connection without a response, and HTTP/2 and HTTP/3 reset the stream with an internal error. A TRACE request without one was reset over HTTP/3 too when its stream ended after its head, and is now served.

## [0.28.1] - 2026-12-24

### Fixed

- A QUIC client that resends its first packet to a busy server no longer leaves a second connection behind, which held its memory until the handshake timeout (#569). A worker that answered one copy with a Retry could serve the next one a second later, when it had room again. It now answers every copy with a Retry. A copy read after the handshake was done could also pass for a new client, and now goes to the connection it belongs to.

## [0.28.0] - 2026-12-24

### Changed

- A large HTTP/3 response takes about 36% less CPU, and one connection moves about 60% more (#545). A connection sent at most nine packets a turn however fast its path was. It now sends what the path's rate allows for a millisecond, up to 43 packets in one call, and each packet costs less to build. A slow path is paced as before.
- A static file is served with one `statx` call where it took two, and a request draws its trace id from random bytes its worker already has, where it asked the system twice (#567).
- `mach-std` moves to `^11.7.0` and `mach-quic` to `^0.32.3`.
- A worker keeps the memory it reuses by size and not by count, up to 1 MiB for each size (#566). A burst of small requests is served from what the one before released, where one HTTP/3 connection with 64 requests at once mapped memory for most of them. A 1 KiB response over HTTP/3 takes 12% less CPU. The most a worker keeps falls from 41 MiB to 14 MiB.

## [0.27.0] - 2026-12-24

### Changed

- A static file of 64 KiB or more is sent by the kernel over cleartext HTTP/1.1, without a copy through hedge (#521). A 1 MiB response takes about 195 microseconds of CPU where it took 730 with 64 connections, and 1,300 with 256. TLS, HTTP/2 and HTTP/3 responses are as before.
- A new HTTP/3 client is served without a Retry while the server can afford it, so its handshake takes one round trip where it took two (#534). Clients that proved no address hold at most a quarter of `max_handshakes`, and past that, or short of memory or connections, hedge sends Retries as before. `retry = "always"` on a listener sends one to every client.
- One slow HTTP/2 upload no longer holds up the other requests on its connection (#541). What its service has not read waits in the connection's receive lane, up to a 16th of `connection_memory_bytes`, and the connection reads on. A connection with no room for it waits as before.
- `mach-http` moves to `^0.29.5` and `mach-quic` to `^0.32.2`.

### Fixed

- A browser that holds an HTTP/3 token from another server under the same name, or from before a restart, connects (#534). hedge never answered it.
- An HTTP/2 client is told to stop a request body nobody will read once its response has left, with RST_STREAM and NO_ERROR, where it had to send all of it (#551). HTTP/3 already did so.
- A response may be of any length (#562). `max_body_bytes` bounded responses too, so by default a file over 16 MiB was answered with 500, and one from an upstream with 502.
- An HTTP/3 client gets the 500 of a service that failed, and its connection goes on (#562). The connection closed without a status. An HTTP/2 connection goes on too, where it closed after the 500.
- A request whose body is over `max_body_bytes` is answered with 413, whether its length is declared or it grows past the limit (#558). HTTP/1.1 answered 400 or closed without an answer, HTTP/3 reset the request, and HTTP/2 lost the whole connection for a declared length.
- An HTTP/2 request that cannot be set up is reset on its own (#558). It took the connection and its other requests down, and kept a later shutdown from finishing cleanly.
- An HTTP/1.1 request answered before its body was sent is no longer logged as failed (#558). 0.26.0 logged "field collection changed outside its configured bounds" for each.

## [0.26.0] - 2026-12-24

### Changed

- A response over TLS goes out in full records, up to four in one write, and an HTTP/2 connection sends the frames of every ready response together (#526). A 1 MiB response over HTTP/2 takes 16 writes where it took 135. With `mach-crypto` 0.31.1, which seals AES-GCM in wide groups, HTTP/2 takes 1.4 ms of CPU for 1 MiB where it took 4.3, and 88 microseconds for 1 KiB where it took 142. HTTP/1.1 over TLS takes 1.5 ms for 1 MiB where it took 2.8.
- A connection that is sending a large response over TLS holds up to about 100 KiB more memory until the client takes it, inside the same limits (#526). One that finds no room for the larger buffers sends a record at a time. The default `memory_bytes` is about 238 MiB for each worker, from 224 MiB.
- `mach-std` moves to `^11.6.0`, `mach-crypto` to `^0.31.1`, `mach-http` to `^0.29.2` and `mach-tls` to `^0.20.2`.

### Fixed

- A client that sends `Expect: 100-continue` is told to go on when a handler first waits for the body, on HTTP/1.1, HTTP/2 and HTTP/3 (#540). hedge never answered it, so such a client waited out its own timer first, which is a second for curl. A handler that answers without reading refuses the body, so the client never sends it, and an HTTP/1.1 connection then closes. The proxy answers the expectation itself and no longer passes it upstream.

## [0.25.0] - 2026-12-24

### Added

- `test/load/delay.sh` checks how long a 1 MiB download and upload take over HTTP/3 with 50 ms of round trip (#527).
- The load lane has a client that opens every stream it is offered on one connection and reads nothing, over HTTP/2 and HTTP/3 (#520).

### Changed

- `server.limits.max_concurrent_streams` is 100 by default and may be up to 1024, where 8 was both the default and the most (#520). HTTP/2 and HTTP/3 connections are offered 100 requests at once, as far as their memory goes. A request's memory is borrowed only while it lives, so an idle HTTP/3 connection takes about 20 KiB less.
- **Breaking:** what one connection may hold no longer follows `max_concurrent_streams` (#520). `memory_bytes` counts on a share for each connection, about 0.9 MiB, and a connection may hold a 16th of `memory_bytes` by default. The default `memory_bytes` is about 224 MiB for each worker, from 239 MiB. `connection_memory_bytes` sets both numbers, as before.
- **Breaking:** `connection_memory_bytes` is all that a connection may hold on every protocol (#527). A QUIC connection's send and receive buffers came on top of it before. They are sized from it now, and a value below 832 KiB is refused when a listener serves QUIC.
- `mach-quic` moves to 0.32.1, which keeps as much data in flight as the path takes (#527). A 1 MiB download over HTTP/3 with 50 ms of round trip takes 0.5 s and an upload 1.1 s, where both took 13 s. One connection sends large responses about 1.6 times as fast.
- A client that opened several HTTP/3 connections for want of requests on each opens one now (#527). One worker serves a connection, so many large downloads by one such client at once share a core where they had several (#545).
- **Breaking:** `mach-http` moves to `^0.29.0`, `mach-quic` to `^0.32.1` and `mach-acme` to `^0.19.0`. hedge's public types carry types of these.
- A turn of an HTTP/2 or HTTP/3 connection visits the requests with something to do and not every open one (#520). HTTP/3 costs about a fifth less CPU a request with 64 in flight.
- **Breaking:** a QUIC connection hedge has no memory for is refused with CONNECTION_REFUSED at once (#529). It waited for memory before, and at the limit most clients timed out. `hedge_quic_connection_memory_waits_total` is gone, and `hedge_connections_refused_memory_total` now counts QUIC connections as well as TCP. `telemetry.metric_series` may be 52 again.
- An open connection that finds no memory with no request in flight is closed at once, where it waited up to `server.timeouts.header_ms` (#529). One with a request in flight still waits, so its response can finish.
- A QUIC connection past a connection limit or a `budget` is refused with CONNECTION_REFUSED too, where it was dropped in silence (#529).
- A worker that refuses connections or requests for want of memory logs a `memory_exhausted` error, at most once a second, with how many it refused (#529).
- Nothing hedge holds is locked in memory any more (#522). `mach-std` moves to 11.5.0, which locks secret storage only for a program that asks. The host's locked memory limit, 8 MiB by default on Linux, held a server to a few hundred QUIC connections, and it no longer applies. The start of the log no longer prints it.
- `mach-std` 11.4.0 is taken too, which sends a batch of datagrams with one system call on Linux. HTTP/3 responses of 64 KB and up cost about a tenth less CPU.
- An idle HTTP/3 connection takes about 38 KiB less memory (#528). The buffers for the client's control and QPACK streams, the QPACK tables and the instruction queues are borrowed from the connection's memory budget while they are in use, where every connection kept them for life.

### Fixed

- A client that cancels one HTTP/3 download keeps the others on its connection (#547). hedge closed the connection with H3_INTERNAL_ERROR, and every other download on it failed.
- The packets an HTTP/3 client sends right behind its handshake are no longer dropped past the eighth (#543). The client took it for congestion, and one large upload in five at 50 ms round trip took 1.8 s where the others took 1.1 s.
- A debug build no longer stops with "a connection holds work and nothing queues it" while an HTTP/3 connection's datagrams are on their way out (#535). Release builds do not make that check.
- A `proxy` service passes the request body to its upstream (#533). It sent the head alone, with neither the body nor the fields that frame it, so an upload arrived empty and could still be answered with success. The body streams through a fixed 8 KiB for each request, at the pace the upstream takes it.
- A service that reads an HTTP/3 request body in more than one piece no longer receives a piece twice (#533).
- A service that answers an HTTP/2 request before its body has ended no longer stalls the connection until the response is complete (#533).
- An HTTP/3 request without a body is retried on another upstream like any other (#533). Its length counted as unknown, which forbids a retry.
- An HTTP/3 request answered before its body has ended is over with its response (#539). The client was never told to stop, so one that had stopped by itself, as curl does, waited until it gave up. A client that stalled in the middle of an upload never saw its 408.
- An upstream that refuses a request body unread and closes has its answer passed on (briar-systems/mach-http#247). The client often got a 502.
- A client that goes away before a proxied request is answered no longer counts as a failure of the upstream (#533). Five in a row took the upstream out of service for a while.
- A client that sends more HTTP/2 requests at once than it was offered has the excess refused, stream by stream (#520). More than 16 while the client read slowly closed the connection.
- The body of a refused HTTP/2 request no longer uses up the connection's receive window (#520).
- An HTTP/3 response is sent as fast as the transport takes it (#520). A body larger than one 8 KiB buffer sent one buffer for each acknowledgment.
- The memory an HTTP/2 stream takes was counted without all of its buffers, so a connection's budget funded fewer streams than it offered (#520).

## [0.24.0] - 2026-12-23

### Changed

- **Breaking:** `telemetry.metric_series` must be at least 53, and a configuration that sets 52 is refused. `hedge_quic_connection_memory_waits_total` is a 53rd built-in series (#514).
- A QUIC connection's datagrams go out as one submission of up to 16, built in a buffer the worker lends it, where each took a submission, a completion and a service pass of its own (#512). The four send buffers every connection carried are gone, about 6 KiB each connection. A datagram the socket refuses is left to loss recovery.
- `mach-quic` moves to `^0.31.0`, which treats a generated datagram as sent (briar-systems/mach-quic#320), so a connection sends what its window and pacer allow in one turn.
- `mach-http` moves to `^0.27.1` and `mach-tls` to `^0.20.1`. HPACK, HTTP/2 frames, field checks and TLS records cost less.
- `mach-std` moves to 11.3.0, which reads the clock without entering the kernel on Linux and makes fewer system calls for each submission. HTTP/1.1 at 1 KB serves about a quarter more requests a second.
- `mach-quic` keeps a closed connection for three probe timeouts instead of twice 3 seconds (briar-systems/mach-quic#324), which on a fast path returns its locked memory within a tenth of a second.

### Added

- `hedge_quic_connection_memory_waits_total` counts the times a QUIC handshake was put off because the host had no memory for its connection (#514).

### Fixed

- An admitted QUIC Initial keeps its place when the connection table cannot grow, and is promoted when memory returns (#514). It was dropped without a count before, and the client waited 1 to 3 seconds for its retries. Connection records are in locked memory, so the default 8 MiB limit reached this at a few hundred connections, live or closing.

## [0.23.0] - 2026-12-22

### Changed

- **Breaking:** the std dependency moves to `^11.0.0`, so a project that also depends on std moves with it. Building needs mach 8.23.0 or later.
- **Breaking:** `mach-crypto` moves to `^0.31.0`, `mach-http` to `^0.27.0`, `mach-tls` to `^0.20.0`, `mach-quic` to `^0.30.0`, `mach-acme` to `^0.17.0`, `mach-pki` to `^0.6.0`, `mach-toml` to `^0.2.0`. hedge's public types carry types of these.

## [0.22.0] - 2026-12-12

### Changed

- **Breaking:** `mach-acme` moves from `^0.15.1` to `^0.16.0`, a breaking minor on its side, and the transitive `mach-json` pin moves to 0.2.0. hedge's public challenge providers carry `mach-acme` types (#508).

## [0.21.0] - 2026-12-12

### Added

- A `[secret.<name>]` declaration may carry `optional = true`. An optional secret whose source is absent leaves its grant empty instead of refusing the generation, and borrowing it answers `BORROW_MISSING`. Absent means the variable is unset or empty, the file does not exist, or an `os` or `application` provider answers zero bytes. A source that is present but unusable still refuses. `admin.auth_secret` may not name an optional secret (#505).
- `${ENV:NAME:-default}` references take the text after `:-` when `NAME` is unset or empty (#505).

## [0.20.0] - 2026-12-11

### Changed

- **Breaking:** `mach-quic` moves from `^0.28.0` to `^0.29.0` and `mach-tls` from `^0.18.0` to `^0.19.2`, each a breaking minor on its side. std moves to `^10.9.0`, crypto to `^0.30.3`, http to `^0.26.2`, acme to `^0.15.1`, pki to `^0.5.2` and toml to `^0.1.2`.
- The compiler range is `^8`, and dependencies are pinned in `mach.toml`. Gitlinks and `.gitmodules` are removed and `/dep/` is ignored. The nested `test/acme` and `test/fuzz` projects are pinned the same way (briar-systems/mach#5311).

## [0.19.1] - 2026-11-24

### Fixed

- Updated `mach-std` to `v10.1.1` to fix `std.memory.buffers` slot table exhaustion when retained chunks fill the initial table inside a connection reservation, eliminating intermittent multi-worker HTTP/3 stalls under concurrent large-body transfers (`briar-systems/mach-std#1163`).

## [0.19.0] - 2026-11-24

### Added

- Added `server.limits.max_concurrent_streams` (default and cap 8) to decouple HTTP/2 `MAX_CONCURRENT_STREAMS` and HTTP/3 `max_requests` from HTTP/1 `max_pipeline_depth` (2), deriving `default_connection_bytes` from the binding per-protocol concurrency footprint (#495).

### Changed

- Updated `mach-tls` to `v0.18.1` (O(1) secret overlap checks, 8-byte unrolled copies, single-copy `record.seal_public`) and `mach-quic` to `^0.28.0` (`v0.28.0`, plain transport managers moved out of welded `assembly.Connection` into plain `assembly.Storage`).
- Decoupled HTTP/1 response write and staging chunks (`WRITE_BYTES = 32768`, `lanes.IO_BUDGET = 98304`) from 8 KiB `READ_BYTES`, and raised `h2.STAGE_BYTES` from 8 KiB to 16 KiB to match `FRAME_PAYLOAD_BYTES` and full TLS 1.3 records (#490).

### Fixed

- Advertise the configured HTTP/3 `max_requests` as QUIC `peer_bidirectional_streams` (`initial_max_streams_bidi`) instead of defaulting to `assembly.H3_REQUEST_STREAMS`, preventing concurrent HTTP/3 clients from hitting immediate `H3_REQUEST_REJECTED` resets (#489).
- Preserved `runtime.unit_ns` when a handshake step already spent `crypto_budget` and included queued arrivals (`runtime.arrivals_held != 0`) in `quic/runtime.has_ready`, eliminating multi-worker QUIC Initial stranding in `epoll_wait` (#493).

## [0.18.2] - 2026-11-24

### Changed

- Updated `mach-std` to `v10.1.0` for small secret slab packing and `std.process.limits.locked_memory()`.
- Log the process locked-memory limit (`RLIMIT_MEMLOCK`) at startup alongside the open-file limit (#484).

### Fixed

- Reduced locked-memory (`VmLck`) footprint across TLS, QUIC, and worker buffer pools so 16-worker Linux hosts stay within the default 8,192 KiB `RLIMIT_MEMLOCK` under 256 concurrent TLS connections (#484):
  - Replaced eager `[MAX_PUMPS]Pump` arrays with a demand-grown `SecretTable[Pump]` (`first_shift = 0`) and one shared per-worker `SecretScratch`.
  - Split `tls_server.Handshake` out of `secure.Session` into its own `SecretTable` and release it when the TLS handshake settles.
  - Moved plain HTTP/3 `requests_slots` from welded `h3_session.Session` into plain `SessionStorage`, and start QUIC welded tables at `first_shift = 0`.
  - Capped secret buffer pool retention to 4 small slab-packed slots and 2 large TLS record chunks per worker.
- Synced `test/acme` and `test/fuzz` Mach 7 dependency pins, always rebuild the release binary in `doc/bench/run.sh`, and record `Memlock` in benchmark output (#485).

## [0.18.1] - 2026-11-23

### Changed

- Updated `mach-std` to `v10.0.1` for Windows secret storage working-set growth.

## [0.18.0] - 2026-11-23

### Changed

- **Breaking:** Migrated to Mach 7 (`mach = "^7"`).
- **Breaking:** Updated dependencies to `mach-std` `^10.0.0` (v10.0.0), `mach-crypto` `^0.30.0` (v0.30.0), `mach-http` `^0.26.0` (v0.26.0), `mach-tls` `^0.18.0` (v0.18.0), `mach-quic` `^0.27.0` (v0.27.0), `mach-acme` `^0.15.0` (v0.15.0), `mach-pki` `^0.5.0` (v0.5.0), and `mach-toml` `^0.1.0` (v0.1.0).

## [0.17.0] - 2026-09-28

### Migration

- **ACME certificates.** A managed certificate is declared only as an `[acme.certificate.<id>]` table, each with `names`, `challenge` and `listener` (#425). `names`, `challenge` and `listener` directly in `[acme]` are refused at load with a message naming the table. The account settings (`directory`, `trust`, `origin`, `contact`, `terms`, `storage`, `renew_before`) stay in `[acme]`. Every certificate stores under `<storage>/<id>/`, with the one account key at the storage root, and there is no migration from the old root layout, so the first start after upgrading issues afresh.
- **Route paths.** A path route whose resolved `path` does not start with `/` is refused at load, "a route path must start with /" (#466).
- **Embedders.** `telemetry.make`, `telemetry_production.make` and `make_recorder` take the worker count or index (#299). The admin `render_metrics` hook becomes `open_metrics` and `fill_metrics`, and `telemetry.metrics` loses `MAX_RENDER_BYTES`, its staging buffer and `render_all` (#462).
- **Toolchain and dependencies.** mach `^6.5`, since mach-http 0.25.1 requires it, and CI seeds mach v6.5.0. std `^9.4`, crypto `^0.26`, tls `^0.16`, quic `^0.25`, http `^0.25` and acme `^0.14`, at v9.4.1, v0.26.0, v0.16.0, v0.25.1, v0.25.1 and v0.14.0, with `test/acme` and `test/fuzz` following. An application that depends on hedge resolves with it, so it moves to ranges these satisfy.

### Added

- Several managed ACME certificates, selected by SNI (#425). Up to `MAX_ACME_CERTIFICATES` (16) certificates share one ACME account, and each has its own manager, schedule, backoff and failure count, so renewing one leaves the others untouched. A generation serves the configured identities alongside every managed certificate installed on its listener, and a managed name takes over a configured identity of exactly the same name. Each certificate registers a health check `acme.<id>`, which does not gate readiness, and `/state` lists every check by name.
- Per-certificate ACME series (#468): `hedge_acme_certificate_expiry_seconds`, `hedge_acme_renewals_total{outcome}`, `hedge_acme_consecutive_failures` and `hedge_acme_last_issued_timestamp_seconds`, each labelled `certificate=<id>`.
- Background task reports as metric series, labelled `task=<name>` and read as `/metrics` streams (#415): `hedge_task_runs_total{outcome}`, `hedge_task_coalesced_total`, `hedge_task_running`, `hedge_task_queued`, `hedge_task_last_duration_ns`, `hedge_task_max_duration_ns`, `hedge_task_last_success_age_ns` and `hedge_task_snapshots_published_total`. They come from `hedge.telemetry.metrics` collectors (`Collector`, `CollectCursor`, up to `MAX_COLLECTORS`), so they take none of `metric_series`.
- `hedge_handoff_served_total{worker}` and `hedge_handoff_kept_total` count where handed-off connections went, and `test/load/handoff.sh` measures the handoff's split and scaling (#299).
- Routes match CONNECT requests by authority (#441). A route with `method = "CONNECT"` carries an `authority` pattern (`host:port`, `*.suffix[:port]` or `*[:port]`) in place of `path`.
- `service.StreamBody` and `service.respond_with_stream`, a response body of unknown length that a producer fills as the engine asks for bytes (#462).

### Changed

- A TLS connection's AES-GCM cipher contexts are borrowed from the worker's buffer pool, as mach-tls 0.16 requires. The pool gains a context-sized secret class, and a connection's TLS lane budget grows by two contexts, so an idle established connection holds exactly those two. Each TLS policy's ticket key ring borrows its keys' contexts from a small pool of its own.
- `/metrics` is streamed a line at a time, so it renders any number of series in constant memory per request, and the 503 `metrics_unavailable` answer is gone (#462).
- The TLS default is the configured `default` name in every generation. Installing an ACME certificate no longer replaces the configured identities or makes the first ACME name the default, and a tls-alpn-01 presentation is served only for the SNI it matches (#425).

### Fixed

- A multi-worker runtime on windows starts: `SO_REUSEPORT` is set only on a listener every worker binds, never on one only the first worker binds for handoff (#149). The test suite passes on windows-x86_64.
- Tests hold their large state on the heap, so no test frame nears the main thread's stack (#471, #473).

## [0.16.0] - 2026-09-27

### Migration

- **Key file permissions.** Every key file hedge reads, a configured TLS private key, a QUIC key file and a key in the ACME store, is refused when group or other can read it, and startup fails with a diagnostic naming the file and the fix, `chmod 600` (#450). Until now only QUIC key files were checked. Windows is not checked.
- **Embedders.** The public `secret.Resolver`, `ResolveFun`, `no_resolver`, `resolve`, `clear` and `MAX_VALUE_BYTES`, `telemetry_production.Options.secrets` and `telemetry.admin.AuthenticateFun` are removed with no shim (#444). The administration credential resolves through `composition.Options.providers` like every other secret.
- **Telemetry.** The built-in metric series rise from 50 to 52 with the stateless reset series (#406), so `telemetry.metric_series` must cover at least 52.
- **Dependencies.** std `^9.3`, crypto `^0.25`, tls `^0.15`, quic `^0.24`, http `^0.25` and acme `^0.13` (#453). An application that depends on hedge resolves with it, so it moves to ranges these satisfy.

### Security

- The administration credential is held in secret-welded storage for the life of the process (#444). `secret.hold` resolves it through the same path as the secrets granted to hosted applications, and `secret.matches` compares a presented bearer token against every byte of it in constant time, declassifying only the verdict. A credential holding a NUL, CR or LF byte is refused with a diagnostic keyed to its declaration, never its value, and its maximum length rises from 512 to 4096 bytes. `doc/SECURITY.md` lists every secret hedge holds and where each becomes public.
- A configured TLS private key is read straight into secret storage and handed to `mach-tls` from there, so it never passes through public memory (#447).
- One exposure check for every key file (#450). `hedge.secret_file` opens a key file once, stats that handle and reads the same handle with `std.filesystem.read_secret_of`, so the file checked is the file read.

### Added

- Stateless resets for QUIC (#406). hedge advertises the handshake connection ID's reset token in its transport parameters, and answers a short-header datagram for one of its codepoints that no connection holds with a stateless reset (RFC 9000 10.3): 42 bytes, sent only for a datagram longer than a reset and at most 64 a second per worker. A datagram for another worker's connection is forwarded, never answered. The token is `HMAC-SHA256(K_reset, cid)` truncated to 16 bytes, computed with mach-crypto's `hmac.sha256_secret` so it stays in secret storage until it is written out. `hedge_quic_stateless_resets_total{outcome}` counts `sent` and `limited`.
- `server.timeouts.linger_ms` (default 5000, 0 for none) bounds how long a closing HTTP/1 connection reads and discards what its client still sends, the lingering close mach-http 0.25 adds (#453). A drain waits for a lingering connection like any other.

### Fixed

- A graceful HTTP/1 drain serves a request that was read while the memory pool could not fund its slot, where it closed the connection over it (#451).

## [0.15.0] - 2026-09-27

### Added

- The host contract moves to version 1.7, which supplies hosted code what laurel#183 asked of it (#423, #427, #420, #421, #422, #439). `doc/HOSTING.md` states each addition, and graft bridges them to laurel (graft#4). Every change is additive, so a binding written against 1.2 builds unchanged:
  - **Bound endpoints (1.3, #423).** `composition.bound_count` and `composition.bound` report every listener as the process bound it, once `supervisor.start` answers `START_OK`: its name, transport, protocols, whether it is secure, and the address its socket holds, so a configured port of 0 reads as the port the system chose. A local listener reports its configured endpoint. The first worker records them once it serves, a listener that cannot read its own address fails the start with `START_RUNTIME`, and hedge's `hedge: listening` lines come from the report, local listeners included.
  - **Connection upgrades (1.4, #427).** A hosted handler names a `TunnelOwner` with `call.tunnel` before it commits a 101, or a 2xx to CONNECT, and once the exchange settles its HTTP/1.1 connection, in cleartext or over TLS, is handed to the owner with the bytes past the request, hedge's waker, the drain deadline and the request arena. The owner answers `TUNNEL_DONE` to close gracefully or `TUNNEL_FAILED` to close abortively, and `abandon` runs once when hedge cuts it. A tunnel keeps its connection, per-peer and memory charges, and a drain or a reload's supersede drains it toward the deadline and cuts it there. On HTTP/2 and HTTP/3 `call.tunnel` answers false until extended CONNECT ships, and no CONNECT reaches a hosted handler yet, since a route path cannot match an authority-form target.
  - **Secrets for hosted code (1.5, #420).** `[application.<name>.secrets]` grants an application `[secret]` declarations under names of its own. Every generation resolves its grants into secret-welded memory before it is published, a `file` secret straight from `std.filesystem.read_secret` and `os` and `application` secrets through a secret-typed `secret.Provider` registered behind the public `secret.Providers` handle in `composition.Options.providers`, and a secret that cannot be resolved refuses the generation. `secret.source` names one application and `secret.borrow` lends it one grant as `contracts.SecretBytes` for a single call, then clears the scratch. The statuses match `task.borrow` and `laurel.secret`. A reload resolves every grant again, so a rotated secret reaches hosted code with the next reload. Values are at most 4096 bytes.
  - **Settings for hosted code (1.6, #421).** `[application.<name>.settings]` is carried without interpretation and flattened under dotted keys. `hedge.settings` copies each published generation, `settings.current` gives a `View` that reads one generation whole through the next reload, and `read`, `read_integer`, `read_float` and `read_boolean` answer statuses 1 to 4 as laurel's `READ_*`. A value that is exactly `${SECRET:name}` must name one of the application's own grants and reads as `READ_SECRET` with the grant's name, never the secret.
  - **The optional lifecycle `reload` step (1.6, #421).** Once a reload publishes, the supervisor calls `service.Lifecycle.reload` for every started application that sets it, again every 10 ms while it answers pending, so the application can take the new generation's settings and secrets. A failure is reported with operation `reload` and leaves the application running. Record literals zero omitted fields, so existing lifecycles are unaffected.
  - **Telemetry from hosted code (1.7, #422).** `hedge.observe` writes an application's log records through hedge's own logger and sink, adding `kind="application"`, `application` and the request's `trace_id`, keys the application may not set. `observe.metric` registers or finds a series named `app_<name>` with an `application` label, at most 64 per application inside `telemetry.metric_series`, and `observe.check` adds up to 4 health checks named `<application>.<name>`, a required one holding readiness. A framework's request span joins hedge's trace by parenting on `active.telemetry`. `telemetry.metrics.find` finds a registered series without registering one.
  - **Stop ordering (#439).** Every stop path, including a failed start and a failed reload, settles the task facility's drain and then every started application's drain before any application stops, and every started application gets drain then stop. A failed start drains toward the instant it failed, so a task run in flight is abandoned at once. In 0.14.0 an abnormal stop could stop an application while a task run it registered was still in flight.
- Tunnel bounds and metrics (#427). `server.timeouts.tunnel_ms` (default 60000, 0 for none) cuts a tunnel whose bytes stand still. `hedge_tunnels_open`, `hedge_tunnels_total` and `hedge_tunnels_abandoned_total` report tunnels per worker, the last counting every cut: at `tunnel_ms`, at a drain deadline, or on a connection failure.
- QUIC connections get spare connection IDs and move on rotation (#404). hedge issues NEW_CONNECTION_ID up to the client's limit, less one table entry kept free, each ID minted for the connection's worker and slot, so a client that moves to a spare reaches the worker that owns it. A listener key rotation raises `retire_prior_to`, moving the connection onto the new codepoint, and the old codepoint is released once the peer retires its IDs, so the next rotation retires it with the connection still open.

### Fixed

- An abnormal stop no longer stops hosted applications before their task runs have drained (#439). See the stop ordering above.

### Changed

- The built-in metric series rise from 47 to 50 with the tunnel series (#427), so `telemetry.metric_series` must cover at least 50. Hosted applications' series share what remains. The checked-in telemetry configurations cover the new minimum.

## [0.14.0] - 2026-09-27

### Migration

- **Configuration.** The `laurel` service kind is now `application`, the kind every hosted application is routed under whatever its framework (#398). Replace `kind = "laurel"` with `kind = "application"`. The old name is refused like any unknown kind, with no alias.
- **Composing laurel.** hedge no longer depends on laurel and no longer ships `hedge.service.laurel` (#398). A laurel application is composed through [graft](https://github.com/briar-systems/graft), which binds it to hedge's host contract. Register it through graft where `hedge.service.laurel.register` was called.
- **Dependencies.** hedge's dependencies are caret ranges, and std moves to 9.2 and mach-http to 0.24 (#430). An application that depends on hedge resolves with it, so it moves to ranges these satisfy.

### Security

- Peer-keyed tables are placed by SipHash under a secret key from the operating system's entropy source, and hedge refuses to start when it cannot draw that key (#403). The admission table seeded FNV with a fixed fallback when the random draw failed, and the cache store and the QUIC arrival index hashed with unkeyed FNV, so a peer could choose inputs that collide. The process draws one key before it builds anything and fails `START_RUNTIME` with `ENTROPY_UNAVAILABLE` without it. A standalone admission manager and each QUIC arrival queue draw their own. A datagram with no valid destination connection ID is no longer indexed, where each one added an entry that was never removed.
- ACME key material is secret-typed for its whole life (#413, #430). Keys live in a bounded ring of 64 secret slots, drawn with `std.memory.secret.random_fill`, signed from in place and wiped on destroy, and a `Key` holds only its public half and a generational handle to its slot. The one declassify is `keys.publish`, which writes the durable key document. Key documents and QUIC key files are read with `std.filesystem.read_secret` and checked in secret storage. `doc/SECURITY.md` states the property and its one crossing.

### Added

- Background tasks, `hedge.task`, in host contract 1.2 (#305). A `Tasks` facility runs registered periodic or triggered tasks as non-blocking steps on one supervisor-owned thread with its own io runtime and `outbound.Loop`. Triggers are single-flight and coalesce, each run has a cancel scope and a deadline, and snapshots are published through caller-owned slots and read by counted leases without waiting on a run. A registered `task.Resolver` fills a secret into scratch the facility owns and zeroizes, `task.borrow` hands it to the task as `contracts.SecretBytes`, and `outbound.secret_header` is the one place such a secret becomes a public header value. `composition.Options.tasks` hands the facility to the supervisor, which starts the thread before hosted applications, drains tasks toward the workers' drain deadline, and counts runs abandoned at drain in the new `StopReport.tasks_abandoned`. The API mirrors `laurel.task` so graft can adapt it.
- QUIC datagrams reach the worker that owns their connection (#174). Every worker binds every QUIC listener with `SO_REUSEPORT` on Linux and darwin, and Windows stays on one worker until #149. Connection IDs are 20 bytes encrypted with the four-pass AES-128 construction of draft-ietf-quic-load-balancers-21, under per-listener keys drawn per process and rotated on every reload, and a datagram whose ID names another worker is forwarded to it over per-pair rings. Retry and NEW_TOKEN keys belong to the listener and every worker shares them. New series count datagrams received, forwarded by direction, dropped by reason and unroutable. On one host over loopback, 4 workers served about 3.6 times one worker's HTTP/3 requests a second and 3.9 times its QUIC handshakes, and 8 workers held 40,000 keep-alives a second with no drop.
- QUIC listener keys from an operator's key file (#405). A listener's `quic_keys` names a file of connection ID, stateless reset and token keys by codepoint and generation, and `quic_host_id` places a host ID in the connection IDs it mints, so hosts that share a key file mint distinct IDs. The file is refused when group or other can read it or when it is malformed. A reload re-reads it, keeps unchanged keys, adds new ones, retires dropped ones, and keeps the old keys with a logged reason when the new file would re-key a codepoint or token generation still in use. Without a file, keys stay random per process. `doc/CONFIGURATION.md` describes the settings and the file format.

### Fixed

- A listener's `max_retry_replay` is accepted (#405). The listener parser checked one field fewer than it lists, so the setting was refused as an unknown field in every configuration.

### Changed

- **Breaking.** The `laurel` service kind is renamed `application` (#398). See Migration.
- **Breaking.** Dependencies are caret ranges at the current family releases (#430): mach-std `^9.2` (v9.2.0, was v9.0.0), mach-crypto `^0.24` (v0.24.1, was v0.24.0), mach-http `^0.24` (v0.24.0, was v0.23.0), mach-tls `^0.14` (v0.14.0), mach-quic `^0.23` (v0.23.0, was v0.22.0) and mach-acme `^0.12` (v0.12.0, was v0.11.0), in the root, `test/acme` and `test/fuzz`, with gitlinks at those releases. ACME's challenge providers and CSR signer use mach-acme 0.12's typed contexts, through one `challenge.Responder` that forwards to the selected kind, and `Manager.provider` is `Manager.responder`.
- A QUIC teardown step that cannot finish waits on the timer wheel for a 10 ms retry, and a closing connection whose HTTP/3 session is winding down is woken by its own events rather than polled (#418, #265). Every such connection was serviced on every turn, so a drain cost work in proportion to the connections closing. With 1,000 clients abandoning in-flight requests, hedge's CPU fell about 8%.

### Removed

- **Breaking.** `hedge.service.laurel` and the laurel dependency (#398). See Migration.
- `hedge.VERSION`, `implementation_ready` and the `hedge.hedge` module that held them (#400). The constant read 0.6.0 and nothing read it.
- `hedge.server`, `src/config.mach` and `src/lib.mach`, which nothing that ships reached (#267). The host contract names full module paths, so none of them was part of it.

## [0.13.0] - 2026-09-27

### Added

- `hedge.outbound`, an outbound HTTPS client for hosted code (#304). A `Client` keeps connections per host, routes and trust anchors, and an `Exchange` runs one request at a time in caller buffers (`begin`, `poll`, `response`, `finish`), with arbitrary request headers and a body. It resolves, connects, completes a mach-tls handshake verified against anchors from `tls.cert.bundle`, and reads content-length, chunked and close-delimited responses, skipping 1xx. A response over the size limit, a timeout and a chain that does not verify each fail with their own cause (`CAUSE_TOO_LARGE`, `CAUSE_TIMEOUT`, `CAUSE_UNTRUSTED`). Every step is a submission and a completion, so nothing blocks the driving thread. A self-delimited HTTP/1.1 response the peer did not close keeps its connection for reuse, and an exchange that finds its kept connection closed reconnects once when its request is replay safe. `hedge.outbound.names` resolves on std's resolver thread and caches briefly, and `outbound.Loop` runs a runtime, that resolution and a client on a thread of its own (`turn`, `fetch`, `close_loop`).
- hedge drives a hosted application's lifecycle (#393). `service.Lifecycle` (`start`, `ready`, `drain(deadline)`, `stop`, each answering done, pending or failed) is recorded beside the handler by `service.register_hosted`, and `hedge.service.laurel.register` registers a laurel application's handler and lifecycle together. The supervisor starts every hosted application before any worker binds, and a failed start refuses the process's start. Each application gets a required readiness check named after it, polled every 10 ms until ready. Shutdown drains every started application toward the workers' drain deadline, and stop runs after the last worker is joined, bounded by `stop_ms`. A drain or stop past its bound is abandoned, logged, and counted in the new `StopReport.applications_abandoned`, and an abandoned drain makes the process exit 75. A reload never restarts an application.
- `doc/HOSTING.md` states hedge's host contract, versioned apart from hedge (#397, #304). Version 1 lists the `pub` items that form the contract (the handler, lifecycle, registry and response helpers in `hedge.service`, the service-facing accessors of `hedge.dispatch.call`, `hedge.wake`, `hedge.clock` and the process-assembly items an embedding program needs), the handler and lifecycle rules, memory and cancellation rules and the stability promise, and says every other `pub` item is internal. Version 1.1 adds the `hedge.outbound` loop, exchange, request and response surface.
- A fuzz lane over every untrusted-input entry point (#370). `test/fuzz` builds a `fuzz` binary with `replay`, `one` and `mutate` modes over 33 boundaries, each with a harness that checks what the entry point promises, and a corpus of 563 inputs. CI builds the lane on every pull request and replays it in debug and release on the heavy tier (a pull request into `main`, or a dispatch with `heavy: all` or `heavy: fuzz`). It found #357, #358 and #373. `doc/VALIDATION.md` describes it.
- A load-lane cell, `test/load/keepalive.sh`, holds 10,000 QUIC connections on a one-second keep-alive and requires no dropped datagram over a 10 s window (#274). CI runs it at 2,000 a second.

### Fixed

- A request whose Host field is missing, repeated, too long or not a valid authority is answered 400, where an HTTP/1.0 request with two Host fields was answered 421 (#377). RFC 9112 §3.2 gives all of these 400. The `MISDIRECTED` dispatch outcome, which nothing else produced, is gone.
- The static service weighs `Accept-Encoding` (#373). `br;q=0` selected the brotli variant the client refused. Each coding now takes its own member's qvalue, else that of `*`, else 0, names match case-insensitively, a repeated coding takes its lowest weight, and every `Accept-Encoding` line is read as one list. The heaviest accepted coding with a variant is served unless `identity` weighs more, brotli wins a tie with gzip and a coding wins a tie with identity. Identity stays the fallback when nothing else is acceptable.
- A response that cannot be sent fails its own stream, never the connection, over HTTP/2 and HTTP/3 (#388). One oversized response header list cancelled every request on the connection. A response refused before any of it is sent is replaced by a bodyless 502, and one refused after it started resets the stream with `H3_INTERNAL_ERROR` or `INTERNAL_ERROR`, so the client learns it is incomplete. The connection fails only when the stream can no longer be reset.
- An HTTP/3 response that fails on a stream the peer already reset settles the exchange rather than failing the connection (#390).
- HTTP/3 refuses a session whose outbound field section limit exceeds the lowered-name scratch, so the two limits no longer agree by coincidence (#376). Lowering already refused an oversized list whole and never wrote past the scratch.
- The live ACME tests take their large fixtures from the heap, so they run under the default 8 MiB stack (#392), and the renewal test compares certificates by their whole encoding without reading a closed manager's storage (#282).

### Changed

- **Breaking.** Dependencies: mach-http v0.23.0 (was v0.21.0), laurel v0.20.0 (was v0.19.0), mach-acme v0.11.0 (was v0.10.0), mach-tls v0.14.0 (was v0.13.0) and mach-quic v0.22.0 (was v0.21.0), each selected by an exact version in the root, `test/acme` and `test/fuzz` and committed as gitlinks (#304, #407). Resolution is flat, so an application that depends on hedge moves with it, and hedge and laurel 0.20 now resolve together. hedge does not use http's new server runner. In the h1 engine hedge drives, a closing engine no longer parses input, so an end of stream seen after the close was submitted cannot leave the connection open.
- ACME runs on `hedge.outbound` and reads its trust anchors with `tls.cert.bundle` (#304). A malformed block in an ACME trust bundle is skipped rather than refusing the bundle. ACME closes its kept connections between runs and resolves its authority once at startup.
- A settled QUIC send runs the transport's pass, not the connection's, unless the settle left connection, session or memory work, and route reconciliation reads each route once (#274). A keep-alive round runs 2 service passes, 2 HTTP/3 drives, 2 generates and 6 reconciles where it ran 3, 3, 4 and 10, about 15% fewer user instructions per received datagram.
- HTTP/2 and HTTP/3 parse pseudo-headers through one module, `hedge.protocol.pseudo` (#379), and the QUIC runtime's arrival, held-datagram and stateless queues are their own modules under `hedge.protocol.quic` (#378). No behaviour changes.
- The storage claim comments say a claim takes the lowest chunk with room and the slot freed most recently in it (#380).

### Removed

- **Breaking.** `hedge.acme.transport`, `hedge.acme.wire`, `hedge.acme.origination` and `hedge.acme.anchors` with `load_bundle`, replaced by `hedge.outbound` and `tls.cert.bundle` (#304).

## [0.12.0] - 2026-09-26

### Security

- A proxy no longer passes a client's own forwarding fields to the upstream (#355). A client could send `Forwarded`, `X-Forwarded-For` or `X-Real-IP` and the upstream read them ahead of hedge's `Forwarded` element, so any upstream that trusted the first element could be told the wrong client address. An inbound `Forwarded`, every `X-Forwarded-*` field and `X-Real-IP` now reach the upstream only when the peer that wrote the request is vouched for: its socket address is in the listener's `trusted_peers` and no PROXY header replaced it. A vouched peer's fields pass as it wrote them and hedge appends its own `Forwarded` element after them, extending the RFC 7239 chain. Otherwise they are dropped, as inbound `traceparent` already was, and the upstream sees only hedge's element. A peer named by a PROXY header is never vouched for, and HTTP/3 requests never are. `doc/CONFIGURATION.md` states the rule beside `trusted_peers`.

### Added

- A `static` service sets `Cache-Control` on what it serves (#306). `cache_control` is the default value and `cache_control_rules`, an ordered array of `{ path, value }`, overrides it per file: the first rule whose glob matches the served file's path relative to the root wins, so `/` matches as `/index.html` and a precompressed variant as the file it stands for. `*` matches within a segment and `**` across segments. The field goes on 200, 206 and 304 responses, for GET and HEAD. A service holds at most 8 rules, each value must be a valid field value, and a reload that changes the policy rebuilds the service.
- A `static` service serves a custom 404 page and takes media type overrides (#307). `not_found = "/404.html"` answers every miss (a missing path, no index, not a regular file, a symlink, a refused target) with that page and status 404, with no validators or Cache-Control, ignoring conditions and ranges. A page that cannot be opened at request time gives an empty 404. `media_types = { ext = "type" }` holds up to 8 extensions, tried before the built-in table for served files and for the page. The built-in table gains `.sh` as `application/x-sh` and `.mach` as `text/plain; charset=utf-8`. `doc/CONFIGURATION.md` gains a "Static files" section covering these keys, `cache_control`, `index` and `precompressed`.

### Fixed

- An HTTP/2 connection whose peer opens more streams than it may before it has seen hedge's SETTINGS keeps serving the streams it accepted (#346). With the default two concurrent streams and four HEADERS sent with the preface, the engine refused stream 5 on its one inline reserve, and hedge never released a refused stream it held no slot for, so stream 7's refusal found no reserve and the engine failed the connection with ENHANCE_YOUR_CALM before streams 1 and 3 were answered. hedge now releases a stream the engine reset or refused that the plane never took, and streams 1 and 3 are served while 5 and 7 get RST_STREAM REFUSED_STREAM.
- The cache revalidates a response that is still fresh but not fresh enough for a request's `min-fresh` (#356). `policy.reuse` took the stale path whenever `age + min_fresh` reached the lifetime, so a response still inside its lifetime computed `age - lifetime`, which wrapped, and a bare `max-stale` served it as stale. Such a response now answers `REVALIDATE`, since RFC 9111 makes it not fresh for this request and `max-stale` and `stale-while-revalidate` apply only past the lifetime.
- A range-spec whose last position is below its first, such as `bytes=5-3`, is ignored and the full representation served with 200, where it was answered 416 (#357). RFC 9110 §14.1.1 makes such a spec invalid, not unsatisfiable, and every other invalid spec was already ignored.
- An HTTP-date with a wrong byte where a separator belongs is no longer parsed as a date (#358). The IMF-fixdate, RFC 850 and asctime parsers now check every `SP` RFC 9110 §5.6.7 fixes, so `Sun, 06xNovx1994x08:49:37xGMT` is not a date and a conditional or cache field carrying it is ignored as the RFC requires.

### Changed

- **Breaking.** hedge moves to mach 6 and the std 9 family (#350): `mach = "^6.2.1"`, mach-std v9.0.0, mach-crypto v0.24.0, mach-tls v0.13.0, mach-quic v0.21.0, mach-http v0.21.0, mach-acme v0.10.0 and laurel v0.19.0, each selected by an exact version in the root and `test/acme` and committed as gitlinks. Resolution is flat, so an application that depends on hedge moves with it. mach 6.2.1 is the floor because it fixes briar-systems/mach#4056, where a test run after a build rejected quic's `#[testing]` constant. CI seeds mach v6.2.1. Tests are named `<subject>__<case>` and pruned to the mach 6 test policy, so 629 run where 674 did (616 unit, 13 live ACME cases), and test-only helpers in production modules are `#[testing]`.
- Runtime tests that waited on the wall clock run on a frozen one (#359). `clock.freeze` and `clock.skip_waits`, both `#[testing]`, stop hedge's monotonic clock and let the runtime's bounded waits pass on it without a real wait, since every monotonic read already goes through `hedge.clock` and `listener.poll` now waits through `clock.wait_ms`. The drain, stop, debug audit, request, handler, handshake, header and keep-alive timeout tests assert on that clock, the TLS ticket rotation test freezes the TLS policy's own clock in place of a two-second wait, and no test asserts on real elapsed time.
- Bearer authentication, replay classification, `schema.set_text` and `schema.add_diagnostic` have a test for each branch that had none (#362).
- hedge builds with no warnings on mach 6.2.1 (#371). The 16 unused imports it reported are gone, 13 in the library and 3 in the `tests` library. The `schema.add_diagnostic` test from #362 no longer uses `schema.WARNING`, which #360 deleted, and fills the cap with errors instead.

### Removed

- Declarations nothing referenced (#360), among them `store_worker.unwoken` with its counter. `schema.Severity` keeps only `ERROR`, and the diagnostic codes keep their numbers.
- **Breaking.** `tls.replace`, `tls.replaceable`, `tls.retired_reclaimable` and `selection.select_quic`, which only tests reached (#361). A certificate is replaced live through `credentials.rotate`, which ACME's installs call, and a TLS reload through `plan.tls_reusable`. QUIC enforces its single `h3` ALPN entry in `quic.runtime`.

## [0.11.0] - 2026-09-26

### Added

- A supervisor and one worker per CPU (#173). The supervisor thread takes the signals, reloads the configuration, drives ACME and installs what it issues, and maintains the TLS policies, on an io runtime and network driver of its own. Each worker starts, serves and stops on a thread of its own with its own io runtime, listeners, timer wheel, buffer pool, proxy runtime, QUIC runtime and compiled plans (`hedge.worker`), and talks to the supervisor through an atomic control record and `io_runtime.wake`. A reload is two phases: every worker builds and checks the candidate before any publishes it, a refusal leaves every worker as it was, and a worker keeps the old generation pinned until its last connection leaves. `server.workers` sets the worker count (one per CPU the process may run on by default, at most 256) and `server.pin_workers` pins each worker to its CPU (the default when more than one serves). On Linux each worker binds every TCP listener with `SO_REUSEPORT` and the kernel spreads connections; the first worker resolves each address and the rest bind beside it. On a platform whose reuseport does not balance (darwin, Windows), and for a local listener, the first worker accepts and hands each connection to the least loaded worker through std's detach and adopt (`hedge.handoff`). QUIC listeners are served by the first worker until #174. The startup log names the worker count, and `net.ipv4.tcp_migrate_req=1` is documented for hosts that stop hedge under load.
- Every process-wide cap is held as per-worker allowances (#173). `max_connections`, the QUIC handshakes in flight and each budget's concurrency and memory are drawn in batches from a shared pool by compare and swap (`hedge.allowance`) and returned above a high-water mark, so the total never exceeds the cap and admission is plain arithmetic on the worker. A worker short of units is woken when another returns some, and a refusal made while other workers held units is counted. The per-peer caps are counted across workers in a table of 256 shards keyed by a seeded peer hash.
- Metrics are recorded per worker and merged on scrape (#173). Each worker writes a registry of its own (`telemetry.Recorder`), a scrape renders every registry summed series by series, and readiness, drain and the final flush are the supervisor's.
- The open-file limit is raised at startup and logged (#173). A configured `max_connections` that does not fit beside every worker's listeners and each io runtime's reserve refuses the start.
- The scale harness (#176, stage 8 of #169). The load lanes gain four cells and the scale lane gains three measures:
  - **`test/load/rate.sh`.** Request rates over HTTP/1.1, HTTP/1.1 over TLS, HTTP/2 and HTTP/3, and full TLS and QUIC handshake rates. Each cell reports the server's CPU per operation, read over the client's own window. It uses `test/load/rate`, a new closed-loop Go client. `LOAD_RATE_WORKERS` runs every cell at several `server.workers` counts and asserts that the rate scales. With it empty the server runs its default worker count.
  - **`test/load/ramp.sh`.** N dials at a fixed rate, with no losses: every dial held, and no QUIC handshake dropped, refused or expired.
  - **`test/load/churn.sh`.** Connect, request and close at a fixed rate for 10 minutes, with a flat resident set and flat CPU per connection.
  - **`test/load/migrate.sh`.** A QUIC connection must survive its client rebinding to a new port.
  - **`test/load/scale.sh`.** It now measures CPU per idle connection per second (asserted flat in N), descriptors and timer entries. It holds from several client processes on their own source addresses, so it reaches 100k, and it counts swapped-out pages in the resident figure.
  - **Clients.** `hold.py` and `h3load` take a source address and a dial rate, and `h3load` takes `-migrate`.
  - **Telemetry.** New gauges `hedge_timers_claimed` and `hedge_timers_armed`, set by each worker and summed on scrape. The built-in series count rises to 40, so `telemetry.metric_series` must cover it.
  - **CI.** The light tier runs the ramp, a minute of churn, the rates and migration.
  - **Measurements.** Release build, one worker, on a quiet host. An idle TCP or TLS connection costs no measurable CPU at 1k, 10k or 100k. An idle QUIC connection with a 15 s keep-alive costs 14.8 µs of CPU a second at 1k and 10.4 µs at 30k. Memory per connection is linear: 12,695 bytes for TCP from 10k to 100k, 22,501 for TLS from 1k to 10k, and 102,846 for QUIC from 10k to 30k.
  - **Problems found.** Past these counts the lane found problems, not figures. At 100k TLS connections hedge held only 62,925, fixed by #294. After 100k TCP connections leave, the server keeps 84.5 MiB more than after 10k, fixed by #295. After 30k QUIC connections close, 12,652 were still live 15 s later, fixed by #330. The migration cell also found that a QUIC connection did not survive its client rebinding its port, fixed by #293.
- The scale and churn lanes record the QUIC listener socket's kernel drop counter (#331). Each QUIC phase prints the datagrams the kernel dropped at the socket and the most bytes its receive queue held against its size, sampled every 0.1 s, and the scale lane prints the release phase's figures beside its check that every connection left, so a cell that fails on stuck connections says whether their closes were dropped. `lib.sh` reads the counters through sock_diag (`ss`) for the one socket, and the burst and ramp lanes use the same helper in place of their own reads of `/proc/net/udp`, which with 30,000 holder sockets cost about two seconds of CPU a read.

### Fixed

- A call the cache sent to its inner service goes back to it when entered again (#302). The cache remembered its choice only for a parked disk hit and for a call it was recording. A call sent on with nothing recorded (a request with an origin precondition, an entry another call was revalidating, no free recording slot, an unkeyed request) was looked up again each time its inner service parked and resumed, counted another miss, and could be answered from an entry stored meanwhile while the inner service still held it. Every such call is now marked with a recorder that records nothing, `call.recorded_by` finds a call's recorder by its head function, and a marked call resumes its inner service without a second lookup. A call that cannot be marked fails.
- A finished HTTP/3 request no longer cancels another request's response body when its deadline passes (#301). Settling a request releases its call and the arena its body reader lives in, then waits for the transport to give up the stream, and the slot kept its request deadline while it waited. Once the deadline passed, the cancellation reached the reader through the released arena, which by then could hold another request's body, so that request was cut short as timed out. A settling request past its deadline also stops reporting progress on every step, which kept its connection spinning on the ready list.
- A QUIC connection survives its client moving to a new address (#293). Dependencies move to mach-quic v0.19.1 in the root and `test/acme`, selected by an exact version and committed as gitlinks. quic 0.19.0 never validated a peer's new path, so hedge could send it no more than three times what it received, and it counted Handshake packet numbers against migration, so a client that rebound early was never followed (mach-quic#232). With a client rebinding each connection to a new source port, 0 of 32 connections carried on before and all 32 do now.
- A request target with a broken percent escape is answered 400 on every protocol (#338). `GET /healthz?q=%ZZ` over HTTP/1.1 used to get an empty reply: mach-http's h1 parser refused the target, and its server engine failed the connection without a response, whatever in the request line or header section it could not parse. Over HTTP/2 and HTTP/3 a broken escape in the query reached the service as a normal request, because the router checked only the path. mach-http 0.20.0 (briar-systems/mach-http#178) hands a head it cannot parse to the host as `EVENT_REQUEST_REJECTED` with the status it owes, and its router refuses a malformed query. hedge pins http `=0.20.0`, with mach-acme `=0.9.0` and laurel `=0.18.0`, the releases that accept it, in the root and in `test/acme`. hedge answers the rejected head with that status (400, 414 for a request line past its limit, 431 for a header section past its limits), a `Date`, an empty body and `Connection: close`, in order behind any request pipelined before it, and then closes the connection, since nothing after the bad head can be framed. The router's refusal is the same 400 every refused target gets. A rejected head never reaches a service, so it has no access log line.
- **Breaking.** A `transport = "local"` listener serves its connections (#298). `connection.make` took the TCP stream and the network driver, so every connection a local listener queued was served on a TCP stream that did not exist and reset. An accepted stream is now a `hedge.socket.Socket`: the stream bound to the driver that owns it, with its transport's operations in an `Ops` table. The listener builds one when it admits a stream (`from_tcp`, `from_local`), and the connection plane, the TLS channel below it and the listener's teardown all submit through it, so nothing above `hedge.socket` names a transport. A supervision test serves sixteen requests over a local listener across two workers, and the second worker serves only what the first hands it. The public API changes:
  - `connection.make` no longer takes a `*net_async.Driver`. Drop that argument: the connection takes its driver from the queued connection's socket.
  - `secure.attach(h, driver, socket, ...)` is now `secure.attach(h, socket, ...)`, where `socket` is a `*hedge.socket.Socket`. Pass the socket in place of the driver and `*tcp.Stream`.
  - `listener.Connection` drops `transport`, `tcp_stream` and `local_stream` for `socket`. Operate on the stream through `hedge.socket` (`submit_read`, `submit_readable`, `submit_write`, `submit_shutdown_write`, `submit_close`, `released`, `local_endpoint`) instead of calling `std.net.async` or `std.net.async.local` on the raw stream.
- An HTTP/1.1 or HTTP/2 connection is no longer closed 300 s after it opened (#294). hedge set every engine timeout it configures but left mach-http's `total_timeout_ns`, a whole-life bound on each connection, at its 300 s default, so a connection held open under a longer `keep_alive_ms` was closed at five minutes whatever it was doing. That is why the scale lane's 100k TLS run held about 63k: its clients opened connections for longer than five minutes, and the first were closed as the last arrived. hedge now sets no lifetime, and a connection ends when its peer closes it or one of the configured timeouts ends it. HTTP/3 had no such bound.
- The store worker's drain test no longer depends on how late a timed wait returns (#327). It slowed each write with a 100 ms wall-clock wait against a 200 ms stop deadline. On the darwin CI runners that wait returned up to 150 ms late while each write took under 4 ms, so no write completed inside the deadline and `stop` gave up. The worker now keeps its time on a `store_worker.Clock`: `stop` judges its timeout on it and `slow_down` spends its delay on it. In service it is the monotonic clock, as before. The test hands the worker a `ManualClock` that moves only when a request runs, so the margin under the timeout is exact whatever the load.
- The two-worker disk cache test no longer depends on how soon a fill lands (#329). Its four clients started on an empty cache and it failed once the origin answered half their 100 requests. The cache does not coalesce concurrent misses, so every request for a path reaches the origin until that path's first fill is published, and a fill is published only after the store worker has written it. On a loaded runner the store worker ran behind the clients, and a probe that slowed it by 1 ms a request reproduced the failure in 9 of 10 runs, with up to 97 origin calls, while the concurrent fills crowded each other out of the store. The test now fills each path in turn and waits for it to be published, then runs the four clients, and asserts exact counts: four misses, four origin calls and four stores, then 100 hits with no further miss, store, eviction or rejection.
- **Breaking.** A proxy's upstream connections take their timeouts from the proxy's configuration (#332). A link's HTTP/1 engine took its idle timeout from the served side's `keep_alive_ms`, and a proxy runtime with no served configuration attached kept mach-http's default 300 s whole-life bound, so no hedge setting controlled how long an upstream connection lived. A `proxy` service now takes `upstream_idle_ms` (default 60000) and `upstream_lifetime_ms` (unset by default, so a connection is reused for as long as it stays open), and a link's engine never has a whole-life bound: the lifetime only stops reuse, so neither setting cuts an exchange in flight. The pool now closes an idle connection once its idle timeout or lifetime passes. Before, the idle deadline was reported to the worker's timer wheel but nothing acted on it. Tests age the pool by handing its poll later instants: a connection allowed an hour idle is still pooled at 301 s and serves the next request, and one past its idle timeout or its lifetime is closed. The public API changes:
  - `link.make` takes a `link.Reuse` after the engine configuration. Pass the idle timeout the connection should keep and its lifetime, for example `link.Reuse{idle_ns: 60000000000, lifetime_ns: opt[u64].none{}}` for the new defaults.
  - `link.link_config(base)` is now `link.link_config(base, reuse)`. Pass the same `link.Reuse`. The result's `idle_timeout_ns` is `reuse.idle_ns` and its `total_timeout_ns` is always `clock.UNBOUNDED_NS`, whatever `base` sets.
  - `schema.Service` gains `upstream_idle_ms` and `upstream_lifetime_ms`. A program that builds a `schema.Service` by hand calls `schema.reset_service` on it (or `schema.reset_graph` on its graph) before setting its fields, so both carry their defaults.
- A proxy service no longer sends a request over another proxy service's pooled upstream connection (#332). Idle connections were matched by service generation and upstream position only, so when two proxy services in one generation each had an upstream at the same position, a request for one could lease the other's idle connection and be sent to the other service's upstream. A pooled connection is now reused only by the service that opened it.
- Concurrent misses of one cache key no longer crowd the store (#341). Every miss that reached the origin before the key's first fill was published started a fill of its own, and an entry being written cannot be evicted, so on a slow disk the fills of one hot path took the shard's slots, evicted other paths and refused later fills: up to 92 rejections and 8 evictions in #329's darwin probe. A key now has at most one fill in flight. A miss that finds its key filling is still answered by the origin but is not recorded, and the cache report counts it in `skipped_fills`. Concurrent misses are still not merged into one origin request (#340). A test holds the store worker's writes while twelve requests for one path miss: the first is recorded, the other eleven are skipped, and nothing is refused or evicted. Without the cap the same test evicts all three stored paths and refuses seven fills.
- What a server keeps after its connections leave no longer grows with the peak (#295). A pending accept holds a slot in the io runtime and the network driver. An accept armed at a peak takes the lowest free slot, which is as high as the peak, and std's tables give a chunk back only once nothing in it is live. So the few accepts left pending after the load had gone kept the tables at the peak's size: 92.8 MB above idle after 100k TCP connections, against 4.1 MB after 10k. Each accept now pends in its own cancellation scope. Each time a worker's connection count halves, an accept that `io_runtime.pins_capacity` says keeps such capacity (mach-std#928) is cancelled and armed again in the lowest free slot. A connection the cancelled accept had already taken is served, since std now hands it over on the cancellation (mach-std#927). hedge pins mach-std `=8.2.0`, the release that carries both, in the root and in `test/acme`, so an application that depends on hedge selects it too. On the scale lane at 10k and 100k TCP connections (release build, one worker), a server keeps 4.6 MB after 100k and 4.2 MB after 10k, and both after-release checks pass.

### Changed

- **Breaking.** Dependencies move to the std 8 family and mach 5.12 (#303, #308): mach-std v8.0.0, mach-crypto v0.22.0, mach-http v0.19.0, mach-tls v0.12.0, mach-quic v0.20.0, mach-acme v0.8.0 and laurel v0.17.0, each selected by an exact version in the root and `test/acme` and committed as gitlinks, with `mach = "^5.12"`. Resolution is flat, so an application that depends on hedge moves with it, and can now use tls 0.11 and later beside it. quic 0.20.0 expands each packet-protection key once and keeps it, instead of expanding it on every packet. Its `init_client` and `init_server` take the connection's secret chunk source, and the QUIC runtime passes `memory.borrowed_secret_source` beside `borrowed_source`. With #274's keep-alive probe (5,000 connections, a 1 s keep-alive, a 20 s `perf stat` window, three interleaved rounds, load average 0.9 to 1.6) hedge costs 34.6 µs of CPU and 226 k user instructions per datagram, against 45.1 µs and 350 k on the old dependencies built with mach 5.10 and 53.1 µs and 416 k built with mach 5.12. No window dropped a datagram. mach 5.12 alone makes the old build 17% slower, and that includes briar-systems/mach#3885, which slows AES-GCM under 5.12 and is being fixed in mach. An idle QUIC connection holds 110,011 bytes against 103,625, and a TLS connection 24,596 against 22,528, because both now keep their AES-GCM keys expanded. The measured run is in `test/load/README.md`.
- The typed secret view reaches hedge's pool through both secret sources (#311). std 8.0.0 carries a typed view of a held secret chunk through the new `SecretSource` member `fn_bind`, and a source that leaves it nil refuses every typed view. `secret_source` and `borrowed_secret_source` forward it to `buffers.secret_bind` on the pool they wrap, as they forward `fn_view`. Without it quic 0.20.0 refuses every connection at init.
- Every cache disk operation runs on a store thread, never on a serving worker (#286). `cache.from_config` with a disk root starts `hedge.cache.store_worker`, a supervisor-owned thread that runs each `disk.Request` a worker submits. The submitting call parks, and the completion reaches the submitter through its own `io_runtime.wake`: `wake.Queue` gains a locked inbox (`wake.post`, `wake.receive`, `wake.posted`, `attach_runtime`, `detach_runtime`) whose settle runs on the owner's thread. `serve.start` attaches the worker's runtime, `route_wakes` and the stop quiesce loop receive the inbox, and the runtime is detached before the listener stops. The queue is bounded by admission: `disk.Executor` gains `admit` and `leave`, and `disk.admit` and `disk.leave` bracket one body's requests (64 bodies, plus a reserve for removals and the purge). A refused hit is served from the origin and counted as a miss, and a refused disk recording is skipped with its response intact. A disk hit reads its first 16 KiB into a per-worker read slot before the response commits (16 slots per worker), and the rest streams from that slot with one chunk read ahead. `cache.close` takes the stop timeout and drains the queue, and `cache.stalled` and `composition.cache_stalled` name what a timed-out stop left, which the binary prints. `store.attach_disk` takes the executor, `call.detach_finalizer` removes a finalizer its owner attached, and `serve.attach_plane_audit` lets the debug audit ask a plane whether it holds work while not due. An enabled cache no longer holds the process to one worker: every worker serves from the one cache, and `spread.count` returns the worker count alone.
- The cache store is safe to share between workers (#285). It is split into shards by the FNV-1a hash of the cache key (`store.make` and `cache.from_config` take the shard count, and the composition passes one, which is exactly the unsharded store). Each shard owns its slots, its share of the body arena and of the memory, disk and entry budgets, and a `std.sync` mutex. The lock is held only across index and arena work: `store.acquire` and `store.release` bracket work on a shard, and functions taking a `*Shard` require it held. A reader pins an entry (`store.pin`, `store.unpin`) before it streams. Eviction, replacement or invalidation of a pinned entry unlinks it from the index at once, and its bytes are freed at its last unpin. Debug builds fill freed arena bytes with `store.POISON`. A hit is answered from a `store.Snapshot` copied into the call's arena under the lock, so a refresh on another worker cannot change fields a response points into. Every disk operation is now a request (`hedge.cache.disk`): a read, a write, a file removal or the startup purge is submitted and completes later, and no request is made with a shard lock held. The inline executor ran each request on the thread that submitted it until the store worker (#286) replaced it. A queued read answers `body.pending` and wakes the call. A reclaimed disk entry keeps its slot and disk charge until its file is gone. Recordings belong to the worker that makes them: `cache.Recorders` (`make_recorders`, `attach_waker`, `drive`, `settling`, `close_recorders`) holds a worker's recordings and, with a disk root, 32 KiB of staging per recording for disk writes. `cache.Bindings` and `cache.Binding` name the worker's `Recorders`. A recording that ends with a write in flight settles through the composition's plane before stop quiesces.
- The QUIC runtime reads a connection's transport deadline once per service pass (part of #274). `refresh_timer` (a `transport.timer` callback and a wheel arm) used to run after each delivered datagram, each `generate` call including the empty one that ends the loop, each settled send, and again at the end of `progress_connection`. Every one of those steps queues the record for a pass that reads the deadline anyway. A keep-alive round (PING in, delayed-ACK timer, ACK out, send settled) now makes 4 reads where it made about 10. On a release build, 5,000 held connections each pinging once a second, measured three times each way with nothing else running: 95.8 µs of CPU per round against 101.7 µs, and 690k user instructions against 706k. #274's profile puts most of the remaining cost in the AES key schedule (mach-crypto#158, mach-quic#230) and in mach-quic's per-callback system call (mach-quic#231). One core still tops out near 10k pings per second, and #274 stays open for those fixes and for a lane cell that pins the rate. `test/load/h3load` takes `-keep-alive`, the PING period, which defaults to half the idle timeout as before.
- **Breaking.** `server.workers` is no longer deprecated: it sets the worker count, and a reload that changes it or `server.pin_workers` is refused (#173). `server.limits.memory_bytes` sizes each worker's buffer pool.
- TLS sessions live in one table per worker, each admission table draws its own hash seed, the HTTP-01 challenge table is read under a sequence that makes a withdrawal mid-read safe, and one handshake claims each TLS ticket key rotation by compare and swap, so none of them is shared unsynchronised between workers (#173).
- `doc/CONFIGURATION.md` states the threading contract of a registered application (#335). Since #173 every worker is handed the same `service.Applications`, so an application in `composition.Options.applications` is entered by every worker at once. hedge keeps each request's state in the arena of the worker serving it, only reads the registry after startup, and never calls the application's lifecycle, which the embedding program runs from one thread. The application synchronizes whatever it shares across requests. The section links laurel's side of the contract.
- A finished HTTP/3 session is released after the turn's socket reads, a bounded number a turn, and its record is no longer zeroed on release (#330). The turn that finished a session used to release it at once: the engine, its streams and chunks, the 23,784-byte `Session` zeroed, and with a table chunk's last session the chunk unwelded. In a burst of closes that was half the QUIC worker's time, so it fell behind its socket and the kernel dropped closes (#296). Now the connection joins a teardown queue, and each turn releases at most `TEARDOWN_BUDGET` (64, one receive batch) of them after its other work, reading the sockets before each release. The connection keeps its session, and so is not released itself, until the queue has released it. A queued connection is woken by the queue rather than polled every turn. The `Session` record is zeroed only by the secret table that holds it, which wipes its welded chunk whole on release (crypto.secret, then std). `h3_session.acquire` arms each field, `begin` no longer resets the request slots a second time, and `free_request` still resets a slot when it claims it. h3's `destroy` leaves the engine zero, and one a refused start wrote is cleared on release. The scale lane's QUIC 30k cell (release build, one worker, a Ryzen 7 5800X3D, two interleaved runs of each build under the exclusive lock) measured this. Before, the socket dropped 13,414 and 12,468 datagrams as the 30,000 connections closed, and 12,812 and 11,956 connections were still live 15 s later. After, it dropped none and every connection left, with the receive queue peaking at 313 KiB and 480 KiB of its 8 MiB. That is on this host at 30k. The receive path's software AES-GCM (mach-crypto#159) is the rest of a close's cost, so a larger burst or a slower core can still outrun the socket.

## [0.10.0] - 2026-09-23

### Changed

- A parked service is entered again only when the wait it named has moved (#131). A wake now names the call it is for (`wake.Waker.call`, `wake.for_call`, and `wake.take` hands back `wake.Wake` records of owner and call), and each protocol binds its calls with a waker derived from its connection's: HTTP/1 names its one exchange, HTTP/2 the stream's slot, HTTP/3 the request's slot. The worker routes a named call to its connection or QUIC record, request body bytes or the body's end stir a service parked on `WAIT_BODY`, and HTTP/1, HTTP/2 and HTTP/3 resume a pending service only when `call.due` says a named wait moved, its wait deadline passed or its exchange was cancelled. Before, a connection re-entered every parked service it held on any event it had: a memory or TLS wake of the connection, another stream's wake, or body bytes for a service waiting on a wake each cost a full re-entry that parked again. The debug missed-wake audit asks the same question in place of its old "pending service parked on nothing" case: a stirred call on a connection or QUIC record no queue holds is work nothing will run.
- The TLS channel queues its own connection, and a pool wake retries what was parked for memory (#195, part of #172). The channel holds its connection's waker. It queues the connection when the engine submits an operation outside a step, and when a TLS completion is routed into it. A completion no longer advances the connection inside the completion callback and then queues it as well. A step brackets the channel with `secure.begin_step` and `end_step`. The step starts whatever the engine submits during it, and `end_step` queues the connection again only for an operation left behind a free lane. Before this, an operation submitted outside a step waited until some later drive happened to start it, which is how #257 happened. Closing an HTTP/2 connection over TLS now takes the channel's completions itself, as the HTTP/1.1 close already did since #257. That close had relied on the inline advance, and without it the two HTTP/2-over-TLS stop tests hung. The worker now routes pool wakes apart from other wakes. A TCP owner's pool wake calls `connection.funded`, which calls `stream.resume` for a lane parked for memory. The retry comes back as a completion that queues the connection. A QUIC owner's pool wake calls `quic_runtime.funded`, which reaches `transport.storage_ready`. Before, `secure.resume` ran on every advance and `storage_ready` on every QUIC wake. New tests cover a TLS handshake held off by the pool, which completes after its account's wake, and a QUIC server flight the pool refused, which goes out only after `funded` routes the wake. With the resume or the `storage_ready` removed, the two tests fail. A third test checks that an idle TLS keep-alive connection is not driven over 50 idle turns. The pool classes the issue names (512, 4096 and 17408 bytes, plain and secret for TLS, plain for QUIC) were already in place, so they did not change.
- A `tests` library artifact holds the test-only modules the executable never reaches (#260). mach#3813 makes `mach test` test one artifact's closure, so on a compiler carrying it `mach test .` collects the 419 tests `bin/main.mach` reaches, and all of `src/test/` and `src/server.mach` (182 tests) run only under `mach test . --lib tests`, whose entry `src/test/all.mach` uses every test module. The two lists together are the 601 tests a whole-source compiler collects, on each target CI tests. `hedge` is marked `default = true`, so on such a compiler `mach build .` and `mach check .` keep to the executable. CI runs `mach test . --lib tests` after `mach test .` in every profile on every leg that tests, through the shared workflow's `test-selections` (briar-systems/.github#98). mach 5.10 still collects every test under either selection, so until hedge moves compiler CI runs the whole suite twice, and `mach build .` there builds the `tests` library as well.
- The debug missed-wake audit asks each engine whether it holds work, rather than guessing from hedge's own state (#261). A connection carrying HTTP/2 answered the audit with no work at all. It now answers with mach-http's `h2.connection.pending_work`: output framed with no write in flight, an event not yet processed, a writable stream or a close. A QUIC record on no list is asked `transport.pending_output` at the audit's instant, and, while its HTTP/3 session polls its engine, `transport.pending_stream_news`. Pending handshake work and a recorded but unapplied cancellation read as work. A send the pool refused does not, until the account's wake reaches `storage_ready`, and stream news on an account waiting for the pool is left to that wake. A record whose wheel entry fires by the end of the tick holding the audit's instant counts as queued, since the fire services it (`timer.fires_by`): time-driven transport work comes due between the turn's timer pass and the audit, and without this the load lane's 1100-connection QUIC cell failed on a debug build. A retiring connection whose close is waiting was skipped. It is now audited on that close: a secure channel or HTTP/2 engine holding work nothing started fails it, which is the shape #257 had. With #258's close pump reverted, the two peer-close composition tests end on the audit's panic within 0.2 s, where before they failed only at their 2 s bound. An HTTP/2 response body that reports pending now clears its stream's writable flag, so the engine does not name a stream that has nothing to send. `serve.audit` and `quic_runtime.audit` take the instant they ask at. Release builds carry none of it.
- Dependencies move to mach-std v7.1.0, mach-http v0.18.0, mach-quic v0.19.0, mach-acme v0.7.1 and laurel v0.16.1 (#261), each selected by an exact version, with `test/acme` selecting the same releases and committing them as gitlinks. std 7.1.0 gives back the `io.runtime` slot, timer, deadline and source capacity a load peak grew (mach-std#868). http 0.18 adds `h2.connection.pending_work` and quic 0.19 adds `transport.pending_output` and `transport.pending_stream_news`, which the debug missed-wake audit asks. acme 0.7.1 and laurel 0.16.1 only widen their http range to `^0.18`.
- The scale lane asserts what a TCP or TLS server keeps after its connections leave (#235). It waits for hedge's open sockets to fall back to the idle count, then requires the resident set above idle to be within named terms that do not grow with the peak: telemetry's log queue (2,099,200 bytes), std's peak slack (1,638,400), one serve slot chunk (1,433,600) and a 1 MiB allowance. A second fresh server holds only the small count, and what the two keep may differ by no more than std's peak slack plus 128 KiB, which fails on a build whose after-release figure grows with the peak (std 7.2.0's buffers slot table fails it over TLS). On this change, release build, 1,000 to 10,000 connections: TCP keeps 3.8 MiB above idle after 10,000 and 2.3 MiB after 1,000, TLS 4.3 and 2.8 MiB. Measured page by page, 20,000 connections leave the same as 10,000 on both. Dependencies move to mach-std v7.4.0 in the root and `test/acme`: net.async's tables (mach-std#874) and the buffers pool's slot table (#878) give back a peak, and reserved slot metadata is backed lazily (#886), so the TCP slope stays at 13,166 bytes per connection where 7.3.0 raised it to 21,031.
- Per-connection records recede when connections leave (#235). A TCP or TLS connection's record lives inline in its serve slot, so the slot table on the compacting slab is its storage, and 10,000 connections leaving hand back every slot chunk above the survivors. Before, each record (10,984 bytes) was allocated on its own and kept on a process-lifetime free list. On this box, with release builds and 10,000 idle TCP connections: dev at 19f347d held 138 MiB and still held 130 MiB after they had closed (a probe using the scale lane's configuration); `test/load/scale.sh` on this change measures 127 MiB while they are held and 13.7 MiB after they close, and for 10,000 idle TLS connections 216 MiB while held and 14.9 MiB after they close (idle baseline 4.6 MiB). A QUIC connection's plain storage and an HTTP/3 session's storage sit beside their welded records in a `storage.Pair` (a plain table and a secret table on one slab, owned as one value), claimed at one index and released with them, where each used to be kept on a free list of its own. The plain half is not zeroed on commit, since its owner arms it on every claim, so a record costs only the pages it writes: the scale lane's QUIC slope is 102,347 bytes per connection (113,634 on 19f347d). 10,000 QUIC connections leaving fall from 982 MiB to 605 MiB as the lane measured it then (859 MiB after release on 19f347d, and 531 and 621 MiB in two earlier runs). That sample was taken while connections were still live (#269). Measured once hedge holds none, the figure is 18.6 and 21.8 MiB in two runs. HTTP/2 sessions sit in a table and a connection holds its session by index. `storage.Recycler` is removed with its last record consumer. The per-request byte chunk classes keep a per-class free list of their own.
- **Breaking.** Dependencies move to the std 7 family (#253): mach-std v7.0.2, mach-crypto v0.20.0, mach-tls v0.10.0, mach-quic v0.18.0, mach-http v0.17.0, mach-acme v0.7.0 and laurel v0.16.0. Each is selected by an exact version (`version = "=7.0.2"`) rather than a `tag/` ref, so the root's selection intersects every requirer's range and `mach dep verify` reports no root override, and the resolved release is committed as a gitlink. `test/acme/mach.toml` selects the same releases the same way, and its resolved releases are committed as gitlinks under `test/acme/dep`, so CI pulls them. std 7 makes `io.runtime.make` take the allocator the runtime draws from: the listener hands its runtime the owner's page allocator, and the ACME transport and the TLS wire test client each hold a page allocator beside their runtime, which is what std 6 built internally. std 7.0.2 fixes a runtime-attached `process.events` source that never ended `io.runtime.wait`, the source hedge's listener sees its stop signals through (mach-std#863).
- A record table's chunk is bounded at 2 MiB of record storage (`storage.CHUNK_BYTES`), so the footprint tracks the live count rather than the top chunk (#234). A slab derives its geometry from its record size once: chunks double from 16 records until the next doubling would pass the bound, and every chunk after that holds the bound (128 QUIC connections, 64 HTTP/3 sessions, 256 TLS handshakes, 128 secure sessions per chunk). Before, chunk k held `16 << k` records and a chunk is committed whole (zeroed, or welded and wiped), so at 100k QUIC connections the top chunk alone was 65,536 welded slots, 693 MiB resident from the 65,537th connection with half of it unused until the 131,057th. Now the resident set at N connections is within one chunk of N slots and one grow is one commit of at most 2 MiB. The fixed 32-entry chunk directories are gone with it (`storage.TABLE_CHUNKS` is removed): the slab's per-chunk state and a plain table's chunk pointers are heap arrays that start at 32 entries on the first grow and double, and a secret table's directory is itself welded (`SecretArray[SecretArray[T]]`), because the language refuses a `SecretArray` a home in plain memory. A deployment below the bound sees exactly the growth it did. `test/load/scale.sh` no longer rounds the QUIC counts to chunk boundaries, and its 100k projection is the per-connection cost times 100k with no capacity qualifier.
- Dependency bump: mach-http `^0.16` (v0.16.0) (#248). The request failure log is coded by the engine's closure before the exchange outcome: `connection_closed`, `transport`, `peer_reset`, `local_reset` or `timed_out` when the engine closed the exchange, and `cancelled`, `timed_out` or `failed` from the outcome only when it did not. The record carries `close_code` (the wire's error code) and `transport_error` (the QUIC error for a transport closure), so a request a connection took with it is no longer logged as a caller cancellation. The HTTP/3 session still walks its request slots on a connection failure to settle its own state, but it no longer stands in for the cause.
- The interop lane's shutdown legs gain an HTTP/3 peer holding a request open across the signal: the drain deadline tears the session down on the real QUIC driver, the stop reports the abandoned exchange and no teardown failure (#248).
- The ACME transport runs on the worker's driver and its completions wake the plane (#250, part of #172). `transport.make` no longer creates a runtime and driver of its own: the manager is attached to the worker's `net_async.Driver` and a plane waker at start (`acme.attach_driver`, from the composition), every operation is bound through the new `hedge.operation` module (the routing contract the listener plane uses for served connections, upstream links and now ACME exchanges: an owner and a settle callback per in-flight operation, routed by context kind), and `origination`'s integer `COMPLETION_CONTEXT` is a bound operation too. A response landing on the worker's runtime is one completion that wakes the plane and completes the exchange, where before it was seen at the exchange's deadline. `begin` submits the connect itself, so the exchange is on the wire before it returns. Cancel and finish are states the release advances on completions: `finish` marks the transport releasing, each cancelled transfer lands, the tls engine is released, the socket is closed under a fresh scope, and `destroy` refuses while any of that is outstanding. The `drain(transport, 50)` loops are gone with the private runtime, and with them the measured 3.2 s worst-case stall of the worker during an ACME cancel. An expiring exchange's own cancel lands as an error completion and is settled as a timeout, not a transport fault, and a cancelled read reporting no bytes is not the stream's end. `manager.quiesce` gives up the exchange in flight for the drain and reports PENDING until its release has landed. The `test/acme` harness drives each test transport on its own runtime and dispatches completions to their bound owners, as the worker does.
- The worker sleeps until something happens: every sweep and the fixed poll interval are gone (#182). `serve.poll` waits with no timeout, and the wait ends at the timing wheel's next deadline, a completion, a signal or a wake. Each plane (the proxy links, the ACME manager) reports its earliest deadline through a `PlaneDeadlineFun` the composition registers with `serve.attach_plane_lifecycle`, and the serving loop arms it on the wheel and drives the plane when it fires or when a link completion or a memory release wakes it, rather than on every turn. A proxy link's deadline is its HTTP/1.1 engine's own timeout, an ACME exchange's is its request deadline, and an idle manager's is its renewal time. The TCP runtime keeps the live slots of the current and the previous service generation on two lists, so a reload moves the whole generation in one splice, the superseded count is a field, the drain deadline is one wheel entry, and a slot in teardown is a counter, not a walk before every wait. The QUIC runtime marks a record superseded at the pump swap that superseded it and counts marks and releases, so `superseded` is O(1). `DEFAULT_POLL_MS` is removed. The sweep survives only as a debug-build assertion: every 64th poll turn (counted in turns, never armed on a timer, so it cannot end a wait and hide a missed wake) routes the worker's wakes and walks the live connections of both generations and the QUIC runtime's live records, and a connection that is on no queue yet holds work its next step would do ends the process with a message. That work is a finished connection not yet retired, a pool wake nobody routed, a TLS completion not taken or an operation a free TLS lane could start, a prologue that can be evaluated, bytes the HTTP/1.1 engine holds and has not submitted, a request whose exchange has not started, or a pending service parked on nothing. For a QUIC record it is a datagram held for a handshake turn, a pool wake nobody routed, or a teardown on neither the ready nor the waiting list. Release builds carry none of it.

### Fixed

- A connection closed in the middle of a TLS handshake returns its TLS buffers before its memory account closes (#280). A stop cancels every connection, and in the ticket rotation case the client had finished its handshake while the server's handshake operation was still running. The close released the secure session at once, `tls.stream.destroy` refused a stream with an operation in flight, and `secure.release` ignored the refusal. The stream's record buffers stayed charged to the account, the account would not close, and the stop reported a teardown failure. `secure.release` now refuses a session whose lanes still run and reports a failed destroy, and the close waits for the cancelled operations to settle (`CLOSE_TLS`, bounded by the stop deadline). The composition tests' stop helper now requires a stop with no teardown failure, which the ticket rotation case did not have.
- A stop no longer waits forever on a close nothing finishes (#273). `serve.stop` waited for its cancelled connections, and then for the planes to quiesce, inside unbounded polls. When a close waited on a wake that never came, the process hung, and so did any test that called stop. The debug missed-wake audit could not catch it, because it only runs at the end of a poll turn and that turn never ended. Now the stop gives up once `server.timeouts.stop_ms` (default 10000) passes with no connection closing. It fails the cancel step, and `serve.stalled` names each TCP connection still open and what its close waits on (`connection.close_wait`). `serve.stalled_quic` counts the QUIC ones. The binary prints both and exits 70. The same deadline bounds the plane quiesce wait and the QUIC runtime's release loop. The serving loop in `main` now hands over to `stop` once the drain deadline has cancelled what remained, so the release binary gets this bound too. The shutdown's drain deadline is now armed on the timing wheel. Before, a wait during the drain ended only on some other event, such as a request timeout. In debug builds, every `serve.poll` wait and every plane quiesce wait is capped at one second. A turn in which nothing completed and no timer fired is audited at once, instead of counting toward the 64-turn pace. The listener's own waits (setup, accept drain, connection close) refuse to wait when the io runtime has nothing in flight, since no completion could end the wait. With #195's `close_h2` reverted, the two HTTP/2-over-TLS composition tests now fail in 1.0 s on the audit's panic in debug and in 10.0 s on the stop deadline in release. Before, both hung until the 60 s timeout that run gave them. Against the release binary with the same revert, a SIGTERM with an idle HTTP/2-over-TLS connection held open exits 70 after 2.3 s (`drain_ms` 300, `stop_ms` 2000) and names the connection as waiting on the HTTP/2 release. The composition harness's `stall_finish` now fails a case whose stop did not finish.
- An HTTP/3 session that runs out of steps with work left is queued for the next turn (#275). `h3_session.advance` answered `STEP_BLOCKED` when its 64-step bound ran out, so the QUIC runtime could not tell a spent budget from a real block and left the record off the ready list. The rest waited for an unrelated event: a datagram, a timer or a wake. Work the engine had already read off the transport, such as a run of control frames, is announced by neither stream news nor pending output. `advance` now answers `STEP_PROGRESS` when its bound runs out, as `connection.advance` does for TCP, and the runtime queues the record on it, as `serve.drive` does. The debug missed-wake audit did not flag this case, since it asked only the transport and a stirred call. It now also asks `h3_session.moving`, whether the session's last step still made progress. A new test runs a real QUIC handshake against the test dialer, then sends a control stream carrying 100 GOAWAY frames. The first turn leaves the record queued with work left, and the audit counts the record once it is on no list. The turns after it finish the work with nothing new delivered. The test fails with the old `advance` or without the re-queue (the record is not queued), and fails without the audit change (the audit counts nothing).
- A proxied request on a reused upstream link is sent at once rather than parked (#131). `begin_attempt` parked the service on its link's wake even when it had taken an idle link that was already ready, and nothing moves a ready link until the request is sent on it. The second proxied request on a client connection ran only because the connection re-entered its parked service on unrelated events, and with re-entry gated it hung.
- An HTTP/3 session's waker names its QUIC connection, not the session's own index (#131). Once the two differed, which the second QUIC connection on a worker reaches, a request's wake went to another record or none, and a parked HTTP/3 request was entered again only by unrelated events. With re-entry gated, an HTTP/3 request proxied to an upstream ended in a 504 at its attempt deadline on every run of the interop leg that covers it.
- The debug missed-wake audit no longer counts a retiring HTTP/2 connection's engine close as work nobody queues (#270). #261 asked a retiring connection's engine `h2.connection.pending_work`, which answers what a host stepping the engine must do. A release does not step the engine: it destroys it once the engine's operations settle, and the only engine work it performs is the nudge that makes a failed engine still holding a stream submit its close. A failed engine with no stream and a read in flight reads its close as ready, so a silent HTTP/2 client closed at the header timeout tripped the audit whenever its read cancellation spanned the turn the audit sampled. That happened on aarch64-linux under qemu, where the composition test failed in all three heavy attempts #270 records, and not on x86_64-linux. The audit now asks `h2.close_work`: whether a pending release would act on the engine now, which is the nudge, once no stream slot is held and the engine has output or a close to submit. Release builds carry none of it.
- The scale lane's QUIC after-release figure measures connections that have left (#269). It was sampled 2 s after the holders exited. A QUIC connection the peer closed stays in mach-quic's 3 s draining period before hedge releases it, so the sample fell inside that window. At 10,000 connections, `h3load`'s one-second keep-alive also sent 10,000 PINGs a second into hedge's socket. The socket dropped 76,396 datagrams during the hold and 2,063 of the closes, so 1,948 connections never saw theirs and stayed live until the idle timeout. `h3load` now keeps connections alive at half the idle timeout, which is the most quic-go allows. It already closed every connection with `CloseWithError` before exiting. Telemetry gains `hedge_quic_connections`, a gauge of the QUIC connections hedge holds, and the built-in series count rises to 38, so `telemetry.metric_series` must cover it. The lane reads the gauge from an admin listener, waits up to 15 s for it to reach zero, and fails if it does not, before it takes the after-release sample. Two runs of `test/load/scale.sh` on the release build at 1,000 to 10,000 connections measured 991 and 994 MiB with 10,000 QUIC connections held, and 18.6 and 21.8 MiB after they left. The previous figure was 569 to 623 MiB, varying between runs.
- A peer that closes an idle HTTP/1.1 keep-alive connection over TLS has it retired as soon as the close is seen (#257). Retiring the connection cancels its engine, and that cancellation queues the engine's transport close on the secure channel, which starts an operation only when driven. The close path drove the channel before the engine queued its close and never after, so the connection waited, with no I/O in flight to wake it, until the keep-alive timeout or shutdown ran its retirement again: the socket sat in CLOSE_WAIT and held its descriptor and its connection record meanwhile. Now closing drives the channel after the engine queues its close and takes what the channel settles, and the close's own completion wakes the connection. Cleartext connections, whose close goes straight to the runtime, and HTTP/2 over TLS were not affected. On the release binary, 100 TLS connections held idle by `test/load/hold.py --tls` and then released left 100 sockets in CLOSE_WAIT and 100 descriptors open for the whole 21 s sampled before, and none 0.2 s after release now. In `test/load/scale.sh` at 200 and 1000 connections the TLS resident set after release falls back as the TCP one does (29.2 MiB at 1000 connections to 20.0 MiB after release, where before it stayed at 29.2 MiB).
- The logged and histogrammed request duration is measured on the monotonic clock (#191). A call is stamped with the monotonic instant it is bound at receipt, and `observe_end` measures from that stamp, so a wall clock step during a request no longer logs a duration of zero (backward step) or the size of the step (forward step). `received_at` on the request metadata stays calendar time for the logged timestamp and for cache age. The other half of #191, the ACME transport deadline, was already moved to the monotonic clock in 0.7.0 (#202): `acme/manager.poll` hands every exchange `clock.instant()` and keeps wall time for the renewal schedule only.

## [0.9.0] - 2026-09-20

The QUIC admission path closes the two gaps a 3000-connection burst exposed on 0.8.0 (#242, #243): the arrival queue never drops a token-bearing Initial while cheaper arrivals are held, and the promotion rule judges a record's remaining time by what a handshake takes to finish, so no handshake is promoted only to expire. Telemetry names both: per-class arrival drops, expiries and the finish estimate.

### Changed

- The QUIC arrival queue is class-aware at its drop site (#242). Under pressure it gives up a duplicate of a datagram it already holds, then a version negotiation, then a first flight the server has not answered, and only then a token-bearing Initial, so a client that has answered a Retry is never the one dropped while cheaper arrivals are held. Before, the queue dropped the newest arrival whatever it was, and under a 3000-connection burst a third to three quarters of the clients had a token Initial dropped and completed only after a PTO step, and a client dropped two or three times arrived past its `handshake_ms` deadline and was refused for lateness the queue had made. `hedge_quic_arrivals_dropped_total` carries a `class` label (`token`, `untoken`, `other`, `duplicate`) in place of the single row, so the built-in series count rises, and `telemetry.metric_series` must cover it. The Initial's token length comes from mach-quic `^0.17` (v0.17.0), which carries it on `ClassifiedDatagram`. `test/load/burst.sh` reports the per-class drop counts and how many clients retransmitted a first flight or a token Initial before admission, counts refusals with drops in its completion check, and asserts token drops are 0. On this box, five consecutive runs: 3000 of 3000 dials complete in 9.1 to 9.5 s, 4517 to 5836 arrivals dropped per run, every one a duplicate the client's PTO sent while its original was held (token 0, untoken 0, other 0), 0 refused. Before, on v0.8.0 in the same cell: 7260 to 13015 dropped per run of which 1812 to 7386 were token Initials, 2912 to 3000 connected, and up to 166 refused for lateness the queue had made.

### Fixed

- The QUIC promotion rule judges an Initial's remaining time by what a handshake takes to finish, not by one crypto unit (#243). The runtime keeps a second running estimate, the wall time from promotion to established (seeded by the first completion, then an EWMA with the same one-eighth step and four-estimate sample cap as the service estimate), and a record with less than that left at its turn is refused, so no handshake is promoted only to spend its crypto and expire on its deadline with the client told nothing. Before, a burst's tail was admitted with tens of milliseconds left and ended neither completed nor refused, and nothing counted it. `hedge_quic_handshakes_expired_total` now counts a promoted handshake that ended on its own deadline, `hedge_quic_handshake_finish_ns` exposes the estimate (the built-in series count is 37), and `test/load/burst.sh` asserts expiries are 0.

## [0.8.0] - 2026-09-19

QUIC handshake admission is bounded and deferred (#164), which closes the two known limits 0.7.0 shipped with: the handshake-burst deadline (#231) and the burst losses (#232). A burst is now drained at read speed, every connection that cannot be served inside its deadline is refused in one RTT rather than started late, and the service rate the rule judges by is a running estimate exposed on the snapshot. The dependency family moves to std 6, and the handshake itself costs about a quarter of what it did on crypto 0.19.

### Added

- QUIC handshake admission is bounded and deferred (#164, closes #231). `server.limits.max_handshakes` (default 256, logged at startup) caps the connections admitted but not yet established; past it a token-bearing Initial waits in the pending queue in arrival order and is promoted one per worker turn as handshakes complete, and the worker does one unit of handshake work per turn. The handshake crypto no longer runs in the receive path: a datagram for a connection mid-handshake, or for an Initial still waiting (routed to it by the connection ID the client was given), is held and delivered on the worker's handshake turn, and the listener reads its sockets between every unit of Retry and handshake work so a burst is drained at read speed rather than at crypto speed. An Initial that could not finish inside its own `handshake_ms` deadline, at the running per-handshake cost (an EWMA over completed handshakes), is refused on arrival or at its turn rather than started late: the server answers with a stateless `CONNECTION_CLOSE(CONNECTION_REFUSED)` under the Initial keys (`quic.listener.refuse`), so the client learns in one RTT rather than after its own timeout. Refusals and drops are separate counters. `server.limits.max_handshakes_per_peer` (absent by default) bounds one address's share. Telemetry gains `hedge_quic_handshakes_in_flight`, `hedge_quic_handshake_service_ns` (the running per-handshake estimate the deadline rule judges by), `hedge_quic_handshakes_{deferred,promoted,completed,dropped,refused}_total` and `hedge_quic_retries_dropped_total`; the built-in series count is 32. `test/load/burst.sh` is the #232 measurement cell: on the release binary a 3000-connection burst leaves the socket drop counter at 0 (before: 75,221), every connection that completes was promoted, and completions match the service rate over the server's handshake deadline (on crypto 0.19: 3000 of 3000 in 9.9 s at 400/s, 7067 arrivals dropped from the hold table, which #242 then classifies).

### Changed

- **Breaking.** Dependencies: mach-std `^6.1` (v6.1.0, was v5.7.0), mach-crypto `^0.19` (v0.19.0, was v0.14.0), mach-tls `^0.9` (v0.9.0, was v0.8.1), mach-quic `^0.16` (v0.16.0, was v0.14.0), mach-http `^0.15` (v0.15.0, was v0.14.0), mach-acme `^0.6` (v0.6.0, was v0.5.0) and laurel `^0.15` (v0.15.0, was v0.14.0), and `mach.toml` requires mach `^5.9`. A consumer must be on std 6.x as well. std 6 reaches hedge in two places: the per-peer admission index is a `map.MapBy` keyed by the seeded address hash, since an `ip.Addr` carries arrays and has no natural hash, and a connection's account opens with a counted `buffers.Budgets`, so an engine that names its own lanes must pass exactly that many and the borrower refuses any other count as misuse. crypto 0.19 runs P-256 on 64-bit Montgomery limbs, so a TLS 1.3 handshake costs about a quarter of what it did. On aarch64 the program turns PSTATE.DIT on before `main` and refuses to start, with status 255, on a processor or kernel without the mode, and CI runs the aarch64 legs with `dit: required`.
- A Retry token is valid for 30 s rather than 10 s. A client accepts one Retry per connection attempt, so a token that expired while its Initial waited, or before the client's PTO retransmission brought it back, stranded that attempt.

### Fixed

- A QUIC handshake still running when the server begins draining is failed at once rather than left to its idle timeout, and a promoted Initial the connection pool refused frees its handshake slot in the same turn instead of blocking every later promotion. Before, a drain with dead handshakes in flight waited on them for the full drain deadline, and one pool refusal under load could stall admission until the deadline refused everything queued behind it.

## [0.7.0] - 2026-09-19

Stage 6 of #169 (#175): an idle connection holds only its protocol state. Every buffer a connection once carried between requests is now borrowed from its worker's pool while bytes are in flight and returned when they are done, the per-stream and per-connection record tables recede to what is actually connected, and the whole reduction is measured on the real binary with a pinned regression guard.

### Added

- `test/load/scale.sh` measures what an idle connection costs on the release binary (#214). For each transport it holds 1000, then 5500, then 10000 connections idle, reads the process's resident set at each step with transparent huge pages disabled, and reports bytes per connection, the two halves of that slope, the address space and mapping count, and the projection to 100k connections. The slope is pinned per transport and a build past the pin by more than 25% fails; CI runs the lane at 200 to 1000 connections. On this release (linux-x86_64): **13,956 bytes per idle TCP connection**, **29,591 per idle TLS connection** (both HTTP/1.1 keep-alive after one served request), and **111,857 per handshake-only QUIC connection**, each linear across the span, projecting to **1.3 GiB, 2.8 GiB and 13.7 GiB at 100k**. The QUIC figure is per welded slot: a secret table wipes a chunk whole when it welds it, so the QUIC counts are taken where every chunk is full and the projection pays for the 131,056 slots 100k connections need. These are the achieved numbers, not the goals in #169 section 4 (1/2/2 KiB), which are not met; the structure is linear and the two largest remaining terms are #234 and #235.
- The scale lane ends with an end-to-end HTTP/3 concurrency check (#220): two throttled requests on one QUIC connection are served at the same time under the default budget, and one after the other under a `connection_memory_bytes` that funds a single request, because hedge advertises only the concurrency its request lane funds.
- `test/load/h3load` holds idle QUIC connections for the scale lane and takes `-dialing N` to bound the handshakes in flight (#214). `test/load/lib.sh` carries what the load lanes share (the generated configuration and credentials, the holders, the HTTP/3 curl), and `hold.py` holds TLS connections with `--tls`.

### Changed

- A QUIC connection's account composes hedge's memory lanes onto mach-quic's supply explicitly (#209, sub-task a). hedge used to hand quic a source advertising only quic's three lanes and silently backfill its own I/O and request lanes inside the account open; on quic v0.14.0's composition contract it now states them directly through `extra_budgets`, `extra_lanes` and `account_handle`. Behaviour is unchanged; this is the boundary the rest of stage 6 sits on.
- An idle HTTP/1 connection holds no response staging buffer (#210, sub-task b). The 8,192-byte staging buffer that lived inline in the connection for its whole life is now borrowed from the I/O lane only while a response body is being serialized and returned when the exchange settles, so an idle keep-alive connection carries none of it. With mach-http's own on-demand read buffer (v0.13.2), an idle HTTP/1 connection now holds only protocol state.
- Handshake buffers are released when the handshake completes (#211, sub-task c). This already held on mach-tls v0.8.1, which returns the handshake input, output, hello and peer-parameter buffers to the TLS lane when hedge destroys the settled handshake write; a regression guard now pins that an established idle connection strands none of them (measured `held = 0`).
- Per-stream HTTP/2 and HTTP/3 state is allocated on demand (#212, sub-task d). Both planes preallocated `MAX_STREAMS` per-stream records inline in the session; each is now borrowed from the request lane when a stream becomes active and released when the stream retires, so an idle connection's memory is independent of how many streams it has served. The HTTP/2 session shrinks from about 167 KiB to about 45 KiB, and about 280 KiB of idle HTTP/3 per-request storage leaves the session. Lane exhaustion refuses just the new stream (`REFUSED_STREAM`, `H3_REQUEST_REJECTED`) rather than failing the connection.
- The request-lane budget is derived, not tuned, so advertised concurrency is always fundable (#219, sub-task d2). Since per-stream state is now borrowed from the request lane, the lane is sized as `max_pipeline_depth × the largest per-stream footprint across every protocol` (`h1_set_bytes`, `h2.set_bytes()`, `h3.set_bytes()`, HTTP/3 binding at about 98 KiB), and advertised HTTP/2 and HTTP/3 concurrency is capped at what that lane funds. hedge can no longer advertise a stream limit it would then refuse.
- Record tables commit chunks as records are claimed and release trailing empty chunks (#213, sub-task e). `src/storage.mach` gains a shared compacting index allocator (the Slab): one index space drawn on by up to `MAX_STORAGES` typed storages that grow and compact in lockstep, a claim taking the lowest free index and the release of a trailing chunk's last live record freeing that chunk and cascading. The connection slots, listener connections, admission peers and leases, the timer wheel, and the QUIC pending-initial and stateless-send tables all migrate onto it, so a table holds chunks in proportion to its live records rather than its high-water mark. Records never move, so a long-lived connection pinned high holds its chunk, which is the correct cost of the raw-pointer contract. Internal storage API changed (`Slab[S1, S2]`, `table_count` renamed to `table_chunks`, a new paired API).
- The secret record tables recede on the same compacting allocator (#222, sub-task e2). The QUIC connection, QUIC handshake, HTTP/3 session and TLS session secret tables, and the secure channel table paired with its session table on one index space, now claim and release through the Slab; a released trailing secret chunk is zeroized and unwelded through `crypto.secret`, not plainly freed. Starting a server with a QUIC listener and no configured `max_connections` allocates no per-connection QUIC storage.
- The per-stream budget is charged against each engine's own footprint (#224). hedge adopts mach-std 5.7.0 and mach-http 0.14.0, whose `stream_footprint` / `request_footprint` functions replace hedge's hand-kept mirror of the engine per-stream chunk list, so the budget tracks the engine rather than restating it. mach-quic moved to v0.14.0 for the composition contract (#207).

### Fixed

- An ACME transfer that completed before its cancel took effect is no longer discarded (#200). Every ACME transport path now accounts the reported bytes before it weighs a cancel or timeout error, and an expired exchange reaps the completion it just cancelled and succeeds when those bytes parse. A finalize response arriving in the same poll as its deadline used to be dropped, restarting the issuance run and spending one of Let's Encrypt's five weekly duplicate certificates, so a repeated race against a slow authority could block renewal for a week.
- `test/acme`'s live drive loops are paced by their wall deadline rather than a round budget (#227, #229). `secure_discover` and its five sibling loops busy-spun a non-blocking poll up to a 400,000-round cap that elapsed in about a second, giving up long before their intended wall deadline; the round cap is removed, the wall deadline is the sole bound, and the loops pace themselves so the async connect gets real time. `origination.failure()` on a channel that never reached TLS now reports OK rather than a spurious internal error.

### Known issues

- A concurrent-handshake burst blows the handshake deadline for a fraction of the connections (#231, present in 0.6.0). A single worker completes about 60 to 110 full handshakes per second (x25519 and P-256), and each connection's TLS handshake deadline is `handshake_ms` (10 s) of wall time, so a burst of about 600 simultaneous handshakes clears too slowly and the connections reached after the deadline are failed: 424 of 600 served, the rest killed after the client's request was already sent. Raising `handshake_ms` to 60 s serves all 600. This is a throughput limit, not a lost-response bug. Faster handshake crypto arrives with the mach-crypto adoption in the next window, #231 is rescoped to refuse a handshake at admission rather than kill it after the request, and multi-core serving (#169 section 5) is the structural fix. The 1100-connection cell in `test/load/run.sh` is this limit's proof and CI skips its served assertion until then.
- A burst of several thousand QUIC handshakes dialled at once loses some to their handshake timeout (#232); holding the handshakes to 64 in flight, all 10,000 complete.

### Tooling

- hedge adopts the family shared release workflow (#204): `cd.yml` runs verify, then full CI, then publish from a `v*` tag push, calling `briar-systems/.github`'s `mach-release.yml`.

## [0.6.0] - 2026-09-18

### Security

- A QUIC datagram that went out whole before its send was cancelled or timed out is now reported as sent (#202). hedge reported it as failed, which refunded its anti-amplification credit and queued its frames again, so an unvalidated peer could draw more than three times what it sent (the rule mach-quic fixed in briar-systems/mach-quic#174).

### Fixed

- An accepted or connected socket now carries the opening number std assigns it, so the driver can tell it apart from a later socket that reuses the descriptor (#171). hedge built these handles from the descriptor alone, which defeated that protection under mach-std 4.
- A connection's socket is only ever closed through the driver that has seen it (#171). When no protocol engine closed it, `connection.close` used to close it directly. The listener now closes it through the driver and returns the slot once the close completes.
- A laurel application's handler timeout is enforced (#171). hedge reads laurel's narrowed deadline after binding a request and times out the exchange scope once a suspended handler is still waiting past it.
- A burst of concurrent HTTP/3 connections no longer leaves the QUIC listener deaf (#145). A connection force-released at its drain deadline skipped the transport's `finish_close` and ignored a refused `assembly.release_closed`, so its slot was reused over a live TLS server and refused every later connection it was given. Each refusal was reported as a runtime failure, which released every QUIC pump and cancelled the pending receive, so the socket was never read again. The forced release now releases the h3 session, finishes the transport's close, destroys the scope and releases the assembly, retrying on later passes until each step completes, and never frees the slot before then.
- A datagram or connection that cannot be handled no longer fails the QUIC runtime (#145). A failed datagram is dropped and a failed connection step is retried or the connection is failed, and both are counted in `quic_runtime.Snapshot` (`datagram_failures`, `connection_failures`). `advance` returns `FAILED` only when a pump can no longer receive.
- TCP connections and QUIC listener sockets close through `net.async` rather than directly (#157). A direct close left any operation the driver still held on a backend resource keyed by the old descriptor, where the next socket to reuse that descriptor would pick it up (briar-systems/mach-std#716). Closing now settles those operations before the descriptor is released. A TCP listener closes through `net.async.submit_listener_close`, new in mach-std v3.3.0, so an accept the driver still holds settles as well.
- A burst of QUIC handshakes no longer loses most of its Retries (#159). A pump held four stateless sends, so a Retry that found them all pending was dropped and its client waited out a timeout: 64 concurrent dials lost 320 of 402 Retries. Stateless sends now grow per pump up to `quic_runtime.MAX_STATELESS_PENDING` (4096) and are released as they complete, and a Retry dropped at that ceiling is counted in `quic_runtime.Snapshot.stateless_dropped`. Bursts of 64 and 200 dials now all connect, in about 1.4 s and 4.6 s, where they connected 56 of 64 and 168 of 200 after 20 s.
- A QUIC connection whose peer left with a response still unacknowledged no longer holds shutdown open (#161). Past its drain deadline the forced release waited for the HTTP/3 session before cancelling the transport, but a request stream only closes once the transport settles it, and with the peer gone and the connection timer off nothing did. The transport is now cancelled first.
- An HTTP/3 request no longer fails about half the time it is served (#202). mach-quic reclaimed a packet-number space's recovery history whenever nothing was tracked in it, without regard for a packet already generated but not yet sent, so a datagram that arrived in that window left the pending send with nowhere to record itself and failed the connection with an internal error. mach-quic v0.13.2 keeps the history while any owner is prepared (briar-systems/mach-quic#190). A stalled HTTP/2 connection whose scope ends mid-drain now reaches its close on its own, following mach-http v0.13.2 (briar-systems/mach-http#123); hedge nudges only a failure that still holds a stream open, which its close releases.
- An HTTP/3 response under many concurrent connections no longer stops short of its last bytes (#163). mach-quic v0.9.3 publishes a send range that crosses a lap of its stream buffer under the right offset, where a range published under the old offset left the next lap unsent and later counted as delivered.

- A budget queue whose head expires now admits the waiters that head was holding back (#181). They used to wait for an unrelated release.
- A connection still making progress at the end of its turn runs again on the next turn (#181). Without this, an HTTP/2 upload over TLS larger than its flow-control window could stall until the request timeout.
- The interop matrix's telemetry leg configures every built-in metric series. It was refused at startup, which stopped the matrix before its remaining legs ran.
- A proxied response body held behind a client's flow-control window no longer spins its connection (#196). The HTTP/1 upstream engine reports the same held bytes on every step, and each report counted as progress, so the connection ran every turn until the window opened. The same held bytes now count as backpressure.
- Every configuration the interop and cache lanes run is built by the loader in the unit suite (#196), so a lane configuration the loader refuses fails `mach test` instead of skipping lane legs.

### Added

- Connection memory comes from one buffer pool per worker (#202). Each connection, TCP or QUIC, opens an account on its worker's pool and borrows TLS records, read and write buffers and per-request memory from it, instead of carrying fixed arrays. An idle HTTP/1.1 connection holds no buffer. `server.limits.memory_bytes` bounds the pool and `server.limits.connection_memory_bytes` bounds one connection. Both default from the other limits and are validated at load. The budget splits into TLS, I/O and request lanes (see Connection memory in `doc/CONFIGURATION.md`).
- Admission refuses a connection the pool cannot fund, keeping an eighth of the pool as headroom for connections already open (#202). A refused TCP connection is closed and counted in `hedge_connections_refused_memory_total`. A refused QUIC Initial is dropped. An open HTTP/2 connection refuses a new stream with REFUSED_STREAM, and HTTP/3 with REQUEST_REJECTED.
- A connection waiting for memory longer than `server.timeouts.header_ms` is closed (#202). Shedding under pressure is deliberate: it keeps the pool for connections that can finish. `hedge_memory_held_bytes`, `hedge_memory_refusals_total` and `hedge_memory_timeouts_total` report each lane.
- `hedge.timer`, a hierarchical timing wheel that will hold every deadline hedge decides (#179, part of #172). It has four levels of 256 one-millisecond slots, covering about 49 days. Entries are intrusive, live in a chunked table and never move, and each level keeps an occupancy bitmap, so arming, disarming and finding the next deadline are constant time. Deadlines are monotonic and round up to the next tick, so nothing fires early. With 100,000 armed entries a re-arm costs 70–100 ns, or about 25 ns when the deadline stays in its slot, against about 2,000 ns for a std io timer's cancel and resubmit.
- `max_retry_replay` on a QUIC `[[listener]]` bounds the Retry nonces its replay store remembers, 65536 by default (#171). mach-quic 0.11 requires the bound. A Retry-token Initial that arrives while the store is full is dropped. Those drops count in `hedge_quic_retry_replay_full_total` and in `quic_runtime.Snapshot.replay_full`.
- QUIC listeners size their UDP socket buffers (#153). `receive_buffer_bytes` and `send_buffer_bytes` on a `[[listener]]` set them, and an absent value asks for 4 MiB to receive and 1 MiB to send rather than the kernel default that a handshake burst overflowed. The size the kernel granted is read back and logged at startup next to the request, since Linux doubles and caps it. The keys are refused on TCP and local listeners, and changing them needs a restart.

### Changed

- **Breaking.** Dependencies move to the mach-std 5 stack (#202): mach-std v5.4.0, mach-crypto v0.13.2, mach-tls v0.8.1, mach-quic v0.13.2, mach-http v0.13.2, mach-acme v0.5.0 and laurel v0.14.0, with `mach = "^5.3"`. Both `mach.toml` and `test/acme/mach.toml` pin mach-std v5.4.0, and `test/acme/mach.toml` also pins mach-http and mach-quic v0.13.2 to override the older selectors mach-acme and laurel carry.
- Every deadline hedge schedules is a monotonic `time.Instant` (#202). Cancel scopes take an optional deadline, and budgets, the drain sequence, dispatch waits, request deadlines, proxy attempts and upstream breakers all run on the monotonic clock. Calendar time is read only for dates, cache freshness and certificate validity. TLS reads both clocks through its policy's clock source, so hedge hands TLS and QUIC no verification time.
- HTTP/2 connection deadlines are the engine's own on mach-http 0.13 (#202). The adapter's stopgap from #189 is gone. `header_ms`, `request_ms`, `keep_alive_ms` and `write_ms` reach the HTTP/2 engine, which also closes every HTTP/2 connection at its total timeout (300 s), as HTTP/1.1 already did. A stalled HTTP/2 stream is reset on its own, and a failed HTTP/2 connection releases every stream's memory when it closes, including streams hedge never saw.
- An HTTP/1.1 connection that has no request in hand and nothing read closes at `header_ms`, following mach-http 0.13 (#202). That covers a client that goes quiet after its TLS handshake, and a connection blocked on memory, which counts as a memory timeout. A quiet keep-alive connection is still bounded by `keep_alive_ms`.
- TLS reads and writes run concurrently on mach-tls 0.8 (#202). The read preemption from 0.5.3 (#196) is removed. A queued write no longer waits behind a read.
- **Breaking.** `telemetry.metric_series` must cover 23 built-in series, up from six, for `hedge_quic_retry_replay_full_total` and the per-lane memory series.
- **Breaking.** `connection.make` takes the worker's `hedge.memory.Memory`, `proxy.attach_driver` takes the pool and the connection budgets, `quic_runtime.RuntimeConfig` takes `memory`, and `quic_runtime.advance` no longer takes a wall time. `serve.PlaneFun` and `serve.PlaneQuiesceFun` take a monotonic `time.Instant`. A laurel test site takes `handler_timeout` as an optional duration, following laurel 0.14.
- The QUIC runtime runs only the connections that have work (#180, part of #172). A settled completion, a fired timer or a state change marks its connection ready, and `advance` services only the ready list, in arrival order. QUIC transport and drain deadlines live in the serving runtime's timing wheel, which also sets the poll timeout, and `hedge.protocol.quic.timers` is removed. 100 held idle HTTP/3 connections cost about 2% CPU, down from 66%. A connection with a teardown step that waits on nothing that wakes it is still visited every turn until #182.
- TCP connections run only when something happened to them (#181, part of #172). Each worker has a wake queue of tagged owners (`hedge.wake`) and a ready queue, and every connection deadline (prologue, request, HTTP/1.1 and HTTP/2 timeouts, a service's wait) is an entry in the worker's timing wheel. The per-turn sweep over every connection is gone. With release builds, 4000 idle HTTP/1.1 keep-alive connections cost 0.2% CPU, down from 2.1%. 2000 idle TLS connections cost 0.2%, down from 1.6%. Measured as the server process's CPU over 10 s after every connection was held.
- A service that reports `SERVICE_PENDING` must say what it waits on with `call.park` (a body, a wake, a deadline) or ask for another turn with `call.yield_turn`, and dispatch fails a pending service that does neither (#181). Budget waiters form a FIFO queue on their budget, and a release wakes the waiter it admits. The proxy wakes the request waiting on an upstream link when that link moves. An HTTP/3 connection with a request in service waits for that request's wake or deadline instead of running every turn, and a queued QUIC initial waits for its budget's wake or its queue deadline. A pending service is still re-entered on any event its connection has (#131).
- **Breaking.** `call.bind`, `budget.charge`, `dispatch.admit`, `connection.make`, `h2.begin` and the HTTP/3 `session.begin` take a `hedge.wake.Waker`. `quic_runtime.RuntimeConfig` takes the worker's `wakes`. `quic_runtime.next_budget_deadline` is removed, `quic_runtime.wake` and `owns` are new, and `budget.relocate` is the only way to move a queued charge.
- **Breaking.** `quic_runtime.RuntimeConfig` takes the worker's `timers`, `quic_runtime.next_deadline` is removed in favour of the wheel's, and `quic_runtime.fire`, `owns_timer` and `has_ready` are new. `quic_runtime.Snapshot.timers` counts armed wheel entries.
- hedge is copyright Briar Systems LLC (#184). The MIT license terms are unchanged.
- **Breaking.** Dependencies move to the mach-std 4 stack (#171): mach-std v4.2.0, mach-crypto v0.12.0, mach-tls v0.5.1, mach-quic v0.11.0, mach-http v0.11.0, mach-acme v0.4.2 and laurel v0.13.3. Both `mach.toml` and `test/acme/mach.toml` carry the std and crypto pins (#171, #186). Errors hedge raises itself now name their kind (`io_error.make`), as std 4 requires. `listener.apply_stream_policy` takes a socket handle rather than a raw descriptor. `connection.stream_released` reports whether the driver has taken a connection's socket. `quic_runtime.PumpConfig.max_replay` is required.
- **Breaking.** `quic_runtime.STATELESS_SENDS` and `quic_capacity.STATELESS_SENDS` are replaced by `MAX_STATELESS_PENDING`, a ceiling rather than a pool size, and `operation_capacity_required` counts one operation per pump (#159).
- mach-quic no longer enforces the TLS handshake deadline once the handshake is complete, so an HTTP/3 connection that outlives `handshake_ms` (a slow reader, or any long transfer) is no longer failed at that moment (#145). mach-quic v0.9.2 no longer fails a connection whose MTU probe is acknowledged after its congestion window has grown past ten datagrams, and a connection that fails while settling acknowledgements can still finish closing, so hedge's shutdown completes after a burst of handshakes (#161). mach-acme v0.3.0 keeps its store owner-only on Windows (#149).

### Known issues

- A burst of QUIC handshakes larger than the server can complete within its clients' timeouts collapses (#164). With 1100 clients dialling at once, about half connect. The same 1100 arriving at 40 per second almost all connect. Bursts of 200 connect in under 5 seconds.
- hedge builds for `windows-x86_64` but is not supported at runtime on Windows (#149). The CI leg for Windows is build-only until that is fixed.
- The TLS stall fix merged from 0.5.2 (#189) is bounded by the timing wheel, not by a deadline carried on std's cancel scope. A TLS operation runs under the scope of the protocol engine that asked for it, and that engine's own deadline (keep-alive, header, request or write) is an entry in the worker's wheel, which times the scope out when it passes.

## [0.5.3] - 2026-09-17

### Fixed

- A proxied response body only reached the client over cleartext HTTP/1.1 (#196). Two causes.
  - Over TLS the connection had already started a read for its next request when a late response became ready, and the TLS channel runs one operation at a time, so the response waited behind a read that only the client could end. HTTP/1.1 stopped after its first 8192 bytes and HTTP/2 never sent the body. A write queued behind a read now cancels that read through its own operation scope, the writes run, and the read starts again unseen by the engine, keeping every byte it had already received. A write is never cancelled this way.
  - HTTP/2 and HTTP/3 carry field names in lowercase only, and the engines refuse anything else. An upstream's `Content-Type` or `Last-Modified` was passed through as written, so the response was refused and the request logged as `cancelled`. hedge now lowers every name it sends on those protocols, headers and trailers alike, and refuses a list it cannot lower rather than truncating it.
- The interop lane now proxies a 156000-byte body over TLS HTTP/1.1, HTTP/2 and HTTP/3 and compares it byte for byte.

## [0.5.2] - 2026-09-17

### Security

- Timeouts were never enforced on a TLS listener once a client had sent its first byte (#189). The TLS adapter ran every TLS operation under a scope root of its own, detached from the connection, so an engine timeout never reached the TLS read in flight, and the handshake ran with no deadline at all. A client that sent part of a ClientHello, finished the handshake and went silent, sent part of a request, or sat idle after a response kept its connection slot, admission lease and descriptor indefinitely. The TLS session now descends from the connection's scope, each engine operation runs under the scope the engine submitted it with, and the handshake runs under the prologue scope that carries `timeouts.handshake_ms`.
- HTTP/2 connections had no connection timeouts (#189). mach-http's HTTP/2 engine has no timeout support, so `header_ms`, `keep_alive_ms` and `write_ms` never applied to HTTP/2. As a stopgap, hedge's HTTP/2 adapter now enforces them itself: `header_ms` until the first request, `keep_alive_ms` while no stream is open, and `write_ms` while a write is pending. The real fix belongs in the engine (briar-systems/mach-http#110), and the stopgap is removed once that lands.
- Mutual TLS was completely broken in 0.5.1 (#190). #168 moved the connection's clock to monotonic time, and the TLS verification time was still derived from it, so client certificates were checked against seconds since boot and every one was refused as expired. The same value drove session ticket key rotation, against a key ring initialised in wall time, so ticket keys never rotated in 0.5.1. Every time hedge hands mach-tls now comes from the wall clock, and the call sites say so. Ticket keys and the replay window live only in memory and are minted fresh in each process, so no ticket survives a restart, whatever the clock. That is why there is no restart test.

Measured with release builds and the default timeouts (`handshake_ms` 10000, `header_ms` 10000, `keep_alive_ms` 75000, `write_ms` 30000). Each probe waited 100 s. The 0.5.1 column is from the #189 report.

| client behaviour over TLS | 0.5.1 | dev before this fix | 0.5.2 |
|---|---|---|---|
| half a ClientHello | still open | still open | closed at 10.0 s |
| full ClientHello, never finishes the handshake | still open | still open | closed at 10.0 s |
| HTTP/1.1: silent after the handshake | still open | still open | closed at 75.1 s |
| HTTP/1.1: partial request header | still open | still open | closed at 10.1 s |
| HTTP/1.1: idle after a response | still open | still open | closed at 75.1 s |
| HTTP/2: silent after the handshake | still open | still open | closed at 10.0 s |
| HTTP/2: preface only | still open | still open | closed at 10.0 s |
| HTTP/2: stalls inside HEADERS | still open | still open | closed at 10.0 s |
| HTTP/2: header block that never ends | still open | still open | closed at 10.0 s |
| HTTP/2: idle after a response | still open | still open | closed at 75.1 s |
| HTTP/1.1: stops reading a 12 MB response | | still open | closed at 30.2 s |
| HTTP/2: stops reading a 12 MB response, with a large flow-control window | | still open | closed at 31.2 s |

A client that stops reading a response is covered by `write_ms` on both protocols. An HTTP/1.1 connection that has sent no request byte yet is idle, so `keep_alive_ms` bounds it rather than `header_ms`, which starts at a request's first byte. The HTTP/2 stopgap applies `header_ms` until the first request.

### Fixed

- Stopping hedge could hang forever on a TLS connection waiting for its next request (#192). The engine's read sat in the TLS adapter's queue, not yet started, and a closing connection never started or failed it, so the connection could not be torn down. A 0.5.1 server with one idle TLS keep-alive client was still running 40 s after SIGTERM. The adapter now settles a queued operation as cancelled or timed out once its scope has ended, without starting it.
- An HTTP/2 connection that failed with a stream the adapter had not yet opened could not be torn down (#189). The adapter now releases such streams before it destroys the engine.

## [0.5.1] - 2026-09-17

### Security

- A client that opened a TCP connection and then sent nothing was never disconnected (#168). The deadline meant to close it after `timeouts.handshake_ms`, which also bounds the TLS handshake, was computed from the wall clock, but hedge's I/O layer enforces deadlines against the monotonic clock, so the deadline was always decades away. Any client could hold connection slots, admission leases and descriptors open indefinitely by connecting and staying silent, on cleartext and TLS listeners alike. Every deadline hedge builds now comes from the monotonic clock. Wall time is used only for calendar purposes: `Date` headers, certificate validity, cache freshness and request timestamps.

### Fixed

- An HTTP/2 request whose handler never completes is reset when `timeouts.request_ms` passes (#168). The stream's deadline was never checked, because a handler that submits no I/O gives the I/O layer nothing to time out.

## [0.5.0] - 2026-09-16

### Changed

- **Breaking.** `server.limits.max_connections` is optional and absent by default, and both it and `max_connections_per_peer` are reloadable (#111, #113). Absent means no cap on any transport: connection storage grows with what is actually connected and the ceiling is the descriptor table and what the allocator will give. Present means a policy cap, applies to every transport, and admission refuses past it exactly as the preallocated pool did. Zero is a configuration error rather than a spelling of no limit. `plan.reload_compatible` no longer treats either limit as startup-owned, since neither sizes any storage.
- **Breaking.** `schema.Limits.max_connections` and `max_connections_per_peer` are `opt[usize]`, and `reset_graph` leaves the global limit absent where it defaulted to 10000. The per-peer default is unchanged at 100.
- The TCP connection pool grows on demand (#113). `listener.Owner` holds its connections in a chunked directory and `serve` holds its slots in another; a record never moves once handed out, so io completion contexts, cancel scopes and body readers keep their pointers. Each `connection.Connection` is claimed from a recycler as a peer is admitted and returned when it retires, so a 106 KiB record exists per live connection rather than per configured one. Starting a server allocates four times where it allocated six, and an idle listener holds no connection storage at all.
- `hedge.admission` grows its peer and lease tables and finds a peer through a hash index seeded once per process, rather than scanning to a preallocated capacity (#113). `make` takes an allocator and `opt[usize]` limits, `retune` moves them, and `destroy` releases what was grown.
- The QUIC connection pools grow on demand (#138). `quic_runtime.ConnectionStorage` (589 KiB) and `h3_session.SessionStorage` (938 KiB) are claimed from recyclers as a connection and its session are taken and returned when they retire, so an idle QUIC listener no longer reserves about 1.5 GiB of address space. `quic_runtime.Connection`, `assembly.SecretStorage` and `h3_session.Session` live in `hedge.storage.SecretTable`s that the runtime grows through `quic_runtime.ControlView`, and a record never moves once its chunk exists. The routing table owns its entries and rehashes into a larger array as it fills, and the timer queue grows its heap and per-slot positions, so neither sentinel depends on a capacity any more. Pending initials grow the same way, and a QUIC runtime's storage is released when it is.
- **Breaking.** `composition.DEFAULT_QUIC_POOL`, `quic_pool_size` and `quic_capacity_required` are removed. `composition.quic_required` says whether a graph needs the QUIC controls, and `make_controls` takes no capacity. `quic_runtime.Storage`, `make_storage`, `route_capacity_required`, `ROUTE_TABLE_LOAD` and `ROUTES_PER_CONNECTION` are removed, `quic_runtime.make` takes only the view and a `RuntimeConfig` of allocator and chunks, and `PumpConfig.connection_limit` and `max_connections_per_peer` are the configured `opt[usize]` limits. `routing.make`, `timers.make` and `h3_session.make_pool` take an allocator in place of caller arrays.
- **Breaking.** `serve.make` no longer takes a pool size or caller-provided slot and connection arrays, which it no longer needs. `serve.slot_at`, `serve.slot_connection` and `serve.last_refusal` expose what a caller used to read out of those arrays; the refusal reason in particular has to be published on retirement now that the record it lived in goes back to the pool.
- `test/load/run.sh` and `doc/bench/run.sh` drop their `max_connections` settings. Both keep `max_connections_per_peer`, which the whole load coming from one address still needs.
- `hedge.service.laurel` resumes a suspended laurel request instead of re-running it (#116). `RequestState` gains laurel's `middleware.Execution`, a pending execution is reported as `SERVICE_PENDING`, and re-entry calls `app.resume` rather than dispatching, binding and executing a second time. The handler is entered once however many reads its body takes.
- The laurel adapter calls `app.abandon` before releasing a context whose execution is still suspended, so a connection that dies mid-suspension still runs every middleware exit half that is owed and cannot leak an admission slot (#116).
- `test/acme` declares `mach-crypto` itself, as it already declares `mach-std`. laurel reaches crypto with a different selection than hedge's other dependencies, and hedge's own root declaration cannot settle a graph where hedge is not the root (#116).
- Dependencies: mach-std v3.2.0, mach-quic v0.8.1, laurel v0.11.0 and mach-crypto v0.9.2, in `mach.toml`, with std and crypto also in `test/acme/mach.toml`, which is the root of its own graph.
  - mach-std: `io.runtime.wait` now collects native readiness on every call, so one connection streaming a response no longer keeps any other socket's readiness from being collected. Concurrent TLS connections are served evenly rather than starved (#122, briar-systems/mach-std#658). The io runtime's slot, completion, timer and source tables grow on demand, so `RESOURCE_EXHAUSTED` means the allocator refused rather than that a configured size was reached, and the linux completion index widened past its 65535 ceiling (briar-systems/mach-std#653). `io.runtime.wait` now returns early only on a timeout or a caller's wake. hedge never wakes a runtime and every wait loops, so nothing depends on that change. v3.2.0 also makes owner-only file modes hold on Windows.
  - mach-quic: QUIC admission, token and listener storage takes an allocator in place of caller-sized tables, so hedge no longer preallocates four arrays of `max_connections` entries per pump bank (briar-systems/mach-quic#100). mach-quic now sizes packets by the validated path MTU, arms a timer for pacing delays, delivers a 1-RTT packet coalesced behind the handshake's Finished, accepts clients with an empty source connection id, follows a peer's key update before acknowledging it, and takes datagrams up to 1500 bytes by default, which matches hedge's pump buffers (#140). Sequential, first-request and single-transfer HTTP/3 stalls are gone (#145).
  - laurel: its handler and middleware signatures changed in v0.11.0: a middleware is now a `before`/`resume`/`after` triple, and a handler returns `handler.Result` (#116).

### Added

- CI runs on the family pipeline, `briar-systems/.github` `mach-lib.yml` with a `gate` job (#147). Pull requests into `dev` run `x86_64-linux`, including `test/acme` against the live ACME stack and the load lane. Pull requests into `main` and dispatches add native `aarch64-linux`, `aarch64-darwin`, `x86_64-darwin`, and `x86_64-windows`, which is build-only (#149). CI no longer runs on push, and the tree is formatted with `mach fmt`.
- `call.finalizer_state`: the service that attached a call's finalizer reclaims the per-exchange state it owns when the call is entered again, so a service that reports itself pending needs no registry of its own (#116).
- `test/load/`, a harness that holds 256 connections open against the real executable and requires every one of them to be served, wired into CI here because it only passes once the mach-std pin has moved. Cleartext runs beside TLS as the control (#122).
- `test/load/` QUIC cells (#138). One server with no limit has to serve 1100 concurrent HTTP/3 connections, and a server capped at 48 has to admit QUIC to exactly what 32 held TCP connections leave, refuse the rest, and then refuse TCP while QUIC holds its share. Five small bodies are also fetched over HTTP/3 one connection at a time, which is the check that stops a change that breaks HTTP/3 outright. The served cells under load do not pass yet (#145), so CI runs the lane with `LOAD_QUIC_SERVED=0`. `test/load/h3load` is a quic-go client for the same cells, run by hand for now.
- `cache: a response is stored when its client stops writing before the answer` constructs the two-completions-in-one-wait pairing rather than waiting for the runtime to produce it, by half-closing the client before the server answers, so it guards the fixes below at any mach-std pin (#133).

### Fixed

- A proxy link that received its whole response is returned to the idle pool even when the client goes away in the same turn the last of that response arrived (#133). The link settles what it already holds before its reusability is judged, and reusability is read from the upstream rather than from how the downstream exchange ended.
- A connection arriving while a finished one is still being torn down waits for its slot instead of being refused, and a poll retires what finished before it admits what arrived (#133). A pool full of live connections still refuses, which is what `max_connections` means; a pool holding a slot open for a teardown does not.
- A connection advances its engine after every completion it settles, not only when the settlement itself reported progress (#133). Two completions for one connection arrive together whenever both are ready at the same native collect, and the second was being applied to an engine that had never been advanced past the first, which discarded a finished response.
- A QUIC connection cancelled on its first delivery, or while its routes and timer were first published, starts its close and is released at the drain deadline (#141). It used to stay cancelling for the life of the process, holding its slot and admission lease, and it kept SIGTERM from ever stopping the server.

### Known issues

- HTTP/3 does not yet hold up under concurrency (#145). With 200 concurrent connections from one client, about half of the QUIC handshakes never complete. A transfer to a client that reads slowly can stop part-way and not resume. Single connections and sequential requests are served, over curl and quic-go alike. A server that has to carry many concurrent HTTP/3 clients should not rely on this release for it.
- hedge builds for `windows-x86_64` but is not supported at runtime on Windows (#149). Its tests fail there, in the ACME store and transport, the cache store, static directories and connection draining. The CI leg for Windows is build-only until that is fixed.

## [0.4.1] - 2026-09-15

### Changed

- `hedge.service.laurel` ends the application's middleware chain through laurel's exported `router.terminal_handler` rather than its own copy of the mapping (#125). Dependencies: laurel v0.10.0.

### Removed

- `example/`, which `demo/` replaced on 2026-09-02 and which nothing has touched since (#123). The `fixed` and `redirect` service kinds it showed are documented in doc/CONFIGURATION.md, and the multi-origin `upstream` form it carried is a commented alternative in `demo/proxy/hedge.toml`.

## [0.4.0] - 2026-09-15

### Added
- `server.limits.call_memory_bytes` and `service.<name>.memory_bytes` bound the memory one request may hold, and a registered application declares what it needs as the last argument to `service.register_application`. See Request memory in doc/CONFIGURATION.md (#84).
- A request that exhausts its memory bound is logged as a `memory_exhausted` error naming its route and bound, and counted by `hedge_request_memory_refusals_total`. The minimum `telemetry.metric_series` is now 6 (#84).
- `composition.Options.applications`: the registry `kind = "laurel"` services resolve against, owned by the embedding program, at startup and at every reload (#81).

### Changed
- Request memory is claimed in chunks as a request asks for it and returned when it settles, instead of a fixed 32 KiB arena carried inline by every HTTP/1 connection, HTTP/2 stream and HTTP/3 request slot (#84).
- An HTTP/2 session is claimed per connection instead of from a table of 16, so the 17th concurrent HTTP/2 connection is no longer refused (part of #92).
- TLS session storage grows with the connections that negotiate TLS instead of refusing the 65th (#112).
- The connection pool sweeps only live slots, so a large `max_connections` no longer costs throughput when idle (#88).
- `hedge.service.laurel.make` takes only the application. The adapter dispatches through the application's own router and fallback, so routes with typed and wildcard parameters work (#82).
- `serve.make` takes the allocator per-protocol storage is claimed from.
- Dependencies: mach-crypto v0.9.1, mach-tls v0.3.1, mach-quic v0.6.1, mach-http v0.8.2, mach-acme v0.2.1, laurel v0.9.2. On the same machine and release build, the server CPU for a TLS 1.3 connection's handshake and first request drops from 573 ms to 20 ms, and for a kept-alive 1 KiB request from 5.25 ms to 0.30 ms (#91, #72).

### Fixed
- A service that suspends on the request body receives it on HTTP/1.1, HTTP/2 and HTTP/3. The host no longer completes the service's own suspended read (#83).
- One QUIC connection's failure no longer shuts down the server, and shutdown completes (#89).
- A process that served an HTTP/3 request exits on SIGTERM instead of spinning. A force-released QUIC connection now cancels its scope before destroying it (#118).

## [0.3.1] - 2026-09-13

### Fixed
- Log method and target as text rather than hex (#77).

### Changed
- Dependencies: mach-std v2.1.0.

## [0.3.0] - 2026-09-13

### Changed
- Migrated to mach 5.0 and mach-std 2.0.0.
- Dependencies: mach-crypto v0.9.0, mach-tls v0.3.0, mach-quic v0.6.0, mach-http v0.8.0, mach-acme v0.2.0, laurel v0.9.0.

## [0.2.1] - 2026-09-05

Validated with the root suite in both profiles, the interoperability matrix
(46 legs) and IR verification on all six targets. The runtime harness
(`test/runtime`) was not run for this release: it peaks near 18 GiB and the
release machine could not provide it.

### Added

- `demo/`: three runnable deployments (a static site, the same over TLS with HTTP/2 and HTTP/3, and a reverse proxy), and `doc/bench/`: a benchmark project against Caddy with a published first run and a comparison of throughput, memory and operation.

### Changed

- Dependencies: mach-http v0.7.6, laurel v0.8.9, mach-tls v0.2.5, mach-quic
  v0.5.9, mach-acme v0.1.9, mach-crypto v0.8.2.
- A TLS client that offers no ALPN extension now selects the listener's
  HTTP/1.1, where the listener serves it, instead of selecting nothing.
  RFC 7301 section 3.2 reserves the `no_application_protocol` alert for a
  client that offered protocols and matched none; a client that offered no
  extension is served without ALPN. HTTP/2 over TLS is reachable only by
  negotiating `h2`, so HTTP/1.1 is the only fallback, and a listener that
  does not serve it still selects nothing. mach-tls v0.2.5 stops failing the
  handshake for a client that sent no extension, which is where the alert was
  raised, and the interoperability matrix gains a no-ALPN OpenSSL leg.

### Removed

- `tools/check-version.sh` and `tools/partial_literal_sweep.py`. The version
  check belongs to the release process rather than a script in the tree, and
  the literal sweep was a workaround for briar-systems/mach#3108, which is
  being fixed in the compiler.

### Fixed

- The QUIC runtime sweeps the connections and queued initials that are live
  rather than the whole pool the configured connection limit reserved. Every
  poll walked all `limits.max_connections` connection slots twice and every
  queued-initial slot three times, whether or not a datagram had arrived, so
  an idle HTTP/3 listener taxed the unrelated TCP path. Both pools now carry
  an intrusive live list beside their existing free list and every sweep
  walks it. At the default limit of 10000, cleartext HTTP/1.1 served
  alongside an idle QUIC listener went from 339 to 511 requests a second.
- A free QUIC connection slot and a free HTTP/3 session no longer have their
  storage written when the pool is prepared. A connection storage is 588 KiB
  and a session 33 KiB, both allocated for the configured connection limit,
  so arming every slot at startup made an idle server resident in that whole
  product. Both are armed when the slot is taken. Peak resident memory for a
  server with an idle QUIC listener fell from 672 MiB to 557 MiB. What
  remains is the secret-welded connection and session arrays, which
  mach-crypto wipes at allocation.
- Every TCP stream hedge owns now disables Nagle's algorithm, on accepted
  connections and on upstream ones alike. Nagle holds a sub-maximum segment
  back until the peer acknowledges the segment before it, and every protocol
  hedge speaks writes a message as more than one segment and then waits for
  the peer to answer, so each exchange paid the peer's delayed
  acknowledgement: 40 ms on Linux. A keep-alive HTTP/2 connection served
  about 22 requests a second at 18 percent processor use and collapsed under
  concurrency; it now serves the same work at the rate the server can
  actually do it. HTTP/1.1 was affected too, at one stalled segment per
  connection rather than one per exchange. The interoperability matrix gains
  a leg that times 100 requests over one HTTP/2 connection, because every
  other leg runs a single client against an idle server and passes at either
  rate.
- A request body the service never reads no longer logs `body ended at a
  different declared length` once the protocol layer has drained it. The
  reader in mach-http compared the bytes the service read with the declared
  length even when the drain owned the remainder (mach-http v0.7.6). A body
  that really ends short of its declared length still fails the exchange on
  every protocol.

## [0.2.0] - 2026-09-02

### Added

- HTTP/3 serving. A `transport = "quic"` listener becomes ready and serves
  instead of refusing before readiness. ALPN inside QUIC selects `h3` per
  listener policy, and an HTTP/3 request reaches the same dispatch
  boundary as HTTP/1 and HTTP/2. Qualified against curl 8.21.0 over
  ngtcp2: the interoperability matrix gains three HTTP/3 legs (ALPN
  selection, a 100000-byte request body, and a byte-identical 156000-byte
  response) alongside its existing legs, and ten consecutive rounds of all
  three against one server process pass.
- `composition.Controls`, a typed secret owner for every welded QUIC
  record. The pump, connection, assembly secret storage, and HTTP/3
  session control records are allocated through `mach-crypto`
  `SecretArray`, and a failed release retains wiped ownership for retry.
- `tools/check-version.sh`, which holds `mach.toml` and `src/hedge.mach`
  to the same release version.

### Changed

- Dependency graph moved to the released QUIC storage split and the
  patches this work surfaced upstream: mach-std v0.34.0, mach-http v0.7.5,
  laurel v0.8.8, mach-tls v0.2.3, mach-quic v0.5.7, mach-acme v0.1.8, and
  mach-crypto pinned explicitly at v0.8.1.
- QUIC connection and pump backing is split between public storage and
  deep-secret storage. `ConnectionStorage` carries the public
  `assembly.Storage`; the deep-secret `assembly.SecretStorage` is owned
  per connection by `Controls`.
- The public `Runtime`, `Reloader`, `Pool`, and every public `*Storage`
  record retain no welded pointer. Code that needs the welded records
  borrows a stack-local `ControlView` that does not outlive the call.
- QUIC listener teardown follows the released lease contract: an
  unpublished listener uses `abort_initialize`, a normal close uses
  `finish_close_result`, and a retained cleanup is retried through
  `retry_cleanup` with the same handle.

### Fixed

- A QUIC connection ID whose sequence number is zero could never be
  published to the routing table, so every accepted connection was
  unreachable. RFC 9000 numbers a connection's first ID zero; the
  generations carry the validity signal, not the sequence.
- `advance` looped on a timer that was re-armed still due, starving the
  I/O completions the connection was waiting on. One pass now services a
  connection's timer once and yields.
- A connection was built with a fresh random connection ID while the
  client addressed the one the server named in its Retry, so nothing the
  client sent could be routed. The connection now adopts the accepted
  initial destination, which is the single local routing ID the
  production core carries.
- Stream scratch was sized at one maximum field where the HTTP/3 engine
  requires two, so every session failed to start and the connection was
  closed as a protocol error.
- A QUIC connection's close period was the process drain budget, so every
  finished connection lingered for the whole budget and shutdown waited it
  out. The connection now drains for the RFC 9000 close period.
- An HTTP/3 failure no longer stops the transport being driven, so a
  queued close still reaches the wire and the drain timer still fires.
- Request data longer than one read buffer is taken one buffer at a time
  instead of being rejected, since the HTTP/3 engine re-presents what has
  not been consumed.
- The secure layer closed sockets with a lifecycle cause where a close mode
  was expected, which selected a graceful shutdown the TLS close never
  accepted, so a server that had served one TLS HTTP/1.1 request could not
  stop. A retiring TLS connection now drives its secure channel to
  completion, and a graceful signal to an engine that is already ending is
  no longer counted as a shutdown failure.

### Removed

- The QUIC listener refusal path. A datagram listener no longer fails
  before readiness with a diagnostic.

## [0.1.0] - 2026-08-27

### Added

- Initial release. HTTP/1.1 and HTTP/2 over TLS 1.2 and TLS 1.3, with SNI,
  ALPN, and client certificates, qualified against curl, OpenSSL, and
  GnuTLS.
- Static files, reverse proxying, bounded caches, virtual host dispatch,
  and ACME over authenticated TLS against a compatible authority.
