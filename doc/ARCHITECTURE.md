# Architecture

## Design rules

1. Data flows from listeners through transport, protocol, service, and response emission in one direction.
2. Each connection has one owner at every instant.
3. Every queue, buffer, parser dimension, timer, and retry policy is bounded or explicitly configured.
4. Cancellation and deadlines are part of contracts, not side channels.
5. Protocol engines do not own application policy.
6. Application handlers do not own connection state.
7. Optional capabilities add no idle work when disabled.
8. Unsupported configuration fails before listeners become ready.
9. Reload constructs and validates a complete replacement state before publishing it.
10. Errors retain structured causes until the product boundary renders or records them.

## Process model

One Hedge process contains five ownership domains:

```text
control plane
  configuration, certificates, admin, reload, shutdown

listener plane
  tcp acceptors, quic endpoints, local sockets

connection plane
  protocol selection, tls, quic, http engines

service plane
  static files, proxy pools, hosted applications

telemetry plane
  logs, metrics, traces, health, readiness
```

The control plane publishes immutable runtime generations. A listener and every connection retain the generation under which they were created. Reload activates a new generation atomically. Old generations remain alive until their connections drain.

The executable and runtime tests enter those planes through one production
composition module. Its runtime record owns every binding array and compiled
plan for the process lifetime. The QUIC runtime inside it owns the public QUIC
state, all of which grows with what is connected: the routes for the
connection IDs clients carry until their handshakes finish, the timers, the
pending initials, and the connection and session storage claimed per
connection. The welded control records for the pump, the connection, its
deep-secret assembly storage, and the HTTP/3 session are owned separately by a
typed secret owner the executable holds for the process lifetime. Its tables
start empty and the runtime grows them, and a record never moves once it
exists. No public record retains one; code that needs them borrows a
stack-local view for the duration of a call. Startup
constructs cache bindings before the resolver and compiles only after both are
stable. A QUIC connection is reached by its own connection ID, minted at accept for
the worker and slot that hold it (#174). The ID is encrypted QUIC-LB style under
its listener's keys, which are process-wide and rotated by every reload, so any
worker decodes any ID and nothing but the key holder learns what it names. A
listener given an operator's key file (#405) takes its keys from the file
instead, so hosts sharing it and a restarted process decode one another's IDs,
and each ID carries its host's ID ahead of the worker. A connection also
offers its client spare IDs minted the same way, up to the client's
`active_connection_id_limit`, so a client that migrates has an unlinkable ID
to move to (#404). After a rotation, a connection raises `retire_prior_to` and
mints its next IDs under the new codepoint. The old codepoint is freed once
the client retires the IDs minted under it, without waiting for the
connection to close. Every ID carries a stateless reset token derived from its
codepoint's reset key (#406). A short-header datagram whose ID decodes to this
worker but names no connection it holds, such as one the server has shed, is
answered with a stateless reset: one smaller than the datagram, never to one
no longer than a reset, and at most `RESETS_PER_SECOND` a second per worker.
A datagram for another worker's connection is forwarded, never answered.
Every worker binds every QUIC listener's address, and a datagram the kernel
delivers to a worker other than its connection's is handed over a bounded
single-producer ring to the one that owns it; a full ring drops it and counts
it. A connection sends through a batch of datagram buffers it borrows from its
worker, one at a time, and returns when the socket has taken it. The completion
generates the next, so a full socket holds back the connection rather than
growing its memory (#512). A batch holds as many datagrams as the kernel takes in
one call, 43 of 1,500 bytes, and the pacer decides how many of them a turn fills:
a millisecond of the path's rate, and an initial window at least (#545). Teardown cancels and releases QUIC operations before
closing their UDP
sockets, then closes certificate management, TLS credentials, proxy state,
cache storage, and static storage. Partial startup follows the same ordering for
every resource it acquired.

## Runtime generation

A generation owns:

- validated listener definitions
- virtual-host lookup tables
- route graphs
- TLS certificate sets and policies
- upstream pools and health state
- cache policy and storage handles
- application instances
- observability sinks
- resource budgets

Mutable per-connection data never enters the generation. Shared mutable services expose explicit synchronization or single-owner message contracts.

## I/O contract

Hedge consumes an operation-completion interface from `mach-std`. The contract must support readiness kernels and completion kernels without changing buffer ownership.

An operation contains:

- a stable token
- operation kind
- resource handle
- borrowed buffer with a lifetime ending at completion
- absolute deadline or no deadline
- cancellation scope
- caller context token

A completion contains:

- the same operation token
- completed byte count or accepted resource
- normalized result
- flags describing end-of-stream and truncation

Submission never implies completion. Cancellation is a request whose resolution also arrives as a completion. Buffers cannot be reused until completion resolves the operation.

Linux epoll and Darwin kqueue backends may perform nonblocking calls when readiness arrives. Windows IOCP submits native overlapped operations. The public ownership rule is identical.

## Transport contracts

### Ordered byte transport

TCP, local sockets, and TLS expose ordered byte reads and writes with:

- partial completion
- vectored I/O
- backpressure
- half-close
- absolute deadlines
- cancellation
- local and remote endpoint metadata
- negotiated protocol metadata

TLS may require reads while an application write is pending, or writes while an application read is pending. Its adapter drives handshake and record state through the same completion interface instead of exposing `want_read` and `want_write` as application concerns.

### Multiplexed transport

QUIC exposes connection and stream operations rather than pretending to be one byte stream. HTTP/3 maps its request streams and control streams directly onto that contract.

## Protocol selection

TCP connections pass through optional PROXY protocol decoding, optional TLS, and application protocol selection. Cleartext listeners select HTTP/1.1 or an explicit HTTP/2 prior-knowledge policy. TLS uses ALPN for HTTP/1.1 and HTTP/2.

QUIC listeners select HTTP/3 through TLS ALPN inside QUIC. Their receive pumps
share the listener completion driver with TCP while retaining independent
connection ownership. The serving loop bounds its wait by the next QUIC timer
deadline. Reload stages every QUIC admission generation before publishing the
new request plan, then gracefully retires connections pinned to the old plan.
An HTTP/3 session that has finished is not released in the turn that
finished it. Its connection joins a teardown queue, and each turn releases at
most one receive batch's worth of sessions (`TEARDOWN_BUDGET`, 64) after its
other work, reading the sockets before each release. So a burst of closes is
read at the receive path's rate and torn down behind it. The connection keeps
its session, and so is not released itself, until the queue has released it.

Each protocol engine translates its connection-specific state into the common HTTP service exchange. The common exchange supports streaming bodies, informational responses, trailers, cancellation, upgrades where the protocol permits them, and peer metadata.

### The request driver

`hedge.protocol.driver` carries a request from its head to the release of its
call: it enters the service, sends the response, ends the request's body and
settles the exchange, with one set of rules for deadlines, refusals, `100
Continue` and failures. A protocol's session keeps what is the connection's: its
engine, its events and its shutdown. It holds a `driver.Request` for each request,
tells it what came, and gives it turns.

What only the protocol can do goes through a `driver.Wire`, a record of functions
over the session: send a head, offer body bytes, credit what was read, reset the
stream. The bytes of a request's body stay in the engine. They are lent to the
request for the length of a turn, and what a read took is credited when the turn
ends, so a body reader never reaches into a session, which holds secrets.

Every protocol is served through it. HTTP/2 and HTTP/3 hold many requests, and
each has all the memory it needs before its service is entered, so one that was
taken can be answered. HTTP/1.1 holds one, in the connection itself, which borrows
the buffer its response is read into only when there are bytes to read. A body the
kernel sends from its file never needs one.

## HTTP service exchange

A request exchange owns:

- immutable request head
- request body reader
- response head builder
- response body writer
- request allocator
- cancellation scope
- absolute handler deadline
- connection and security metadata
- structured telemetry context

The request allocator is reset only after request-body disposition and response completion are resolved. A handler that leaves a body unread must explicitly drain it, reject it, or make the connection non-reusable. Once the response to an HTTP/3 request has left and its body is unread, the client is told to stop sending with H3_NO_ERROR.

A client may hold its body back until it is told to go on, with `Expect: 100-continue`. hedge sends `100 Continue` when a handler first waits for that body, on every protocol. A handler that answers without reading refuses the body, and the client learns the status before sending any of it. HTTP/1.1 can't say whether the body follows such an answer, so the connection closes behind it with `Connection: close`. The proxy answers the expectation itself and doesn't pass it upstream.

A service may attach one request finalizer to the common call. The protocol owner
runs it exactly once after the exchange reaches its terminal state and before the
request allocator is reset. This is where an application framework receives the
authoritative response status, transfer counters, and cancellation reason. A
finalizer failure does not prevent memory or transport cleanup, but it fails the
owning connection or stream so the lifecycle error remains observable.

A service layer may also attach one pre-commit response interceptor. It runs once
after the inner service has resolved ownership of the request body and before the
response becomes visible to a protocol engine. The interceptor may continue with
the proposed response or replace a proposal whose body is absent or can be
cancelled to a terminal state synchronously. Replacement resets only the response
builder. It preserves the inner service's request-body disposition and returns to
the same outer commit, so neither ownership nor commitment is repeated.

HTTP/1.1 processes ordered exchanges while respecting pipeline bounds. HTTP/2 and HTTP/3 process independent streams subject to connection and stream flow control. The service API does not expose those differences as mutable connection operations.

A request body its service is slow to read waits with its own stream, up to the window hedge gave that stream, so the connection's other streams go on. HTTP/3 keeps it in the transport and HTTP/2 in the connection's receive lane. An HTTP/2 connection too small for that lane, or that has filled it, reads nothing more until the service does.

A client that still sends a body once its response has left, when nobody will read it, is told to stop without an error: with STOP_SENDING over HTTP/3 and RST_STREAM over HTTP/2.

## Service dispatch

Virtual-host selection precedes route selection.

A host declares a set of names, and every one of them is a name that host answers to. A route on a host is compiled once per name, so the set is the contract rather than the first entry in it. Names within a host block are unordered: position confers no precedence, because every name of a host produces an equally specific pattern for the same route.

Precedence between patterns is by specificity, never by declaration order:

1. an exact name outranks a wildcard suffix, which outranks the any-host pattern
2. between two wildcard suffixes, the longer suffix wins
3. a pattern naming a port outranks one that does not
4. then path specificity, then method specificity, then configuration order

Only the last of those is positional, and it is reached only when two patterns are equally specific in every other respect. Two routes that compile to the same host pattern, path, and method are a configuration conflict and are refused before the generation is published, rather than one silently shadowing the other.

A route resolves to one of:

- static file service
- reverse proxy service
- load-balanced upstream service
- redirect or fixed response
- hosted application, of any framework, through its binding
- native handler implementing the HTTP service contract

Middleware wraps services through explicit before, after, and error paths. The core does not build a heap-allocated chain for every request. A compiled route graph references immutable middleware plans.

## Static files

The static service owns path normalization, root confinement, index selection, metadata, conditional requests, ranges, precompressed variants, content type, cache headers, and file transfer.

Filesystem paths are never constructed by concatenating an untrusted request target. Resolution works from normalized decoded segments against an opened root. Symlink policy is explicit. File identity is revalidated when required by the platform.

A body of 64 KiB or more is lent to the HTTP/1.1 engine as a range of its open file. Over cleartext the kernel sends it to the socket, at most 1 MiB at a time so one client does not keep its worker. The file stays open until a send has settled, which a closing connection waits for. Everything else is read through a bounded buffer: a smaller body, a response a recorder copies for the cache, HTTP/2, TLS and QUIC, which encrypt or frame the bytes in userspace, and a file system that cannot send this way.

## Reverse proxy

The proxy owns upstream selection, connection pooling, DNS refresh, health checks, retries, circuit breaking, request and response transformation, forwarded metadata, upgrade tunnelling, and backpressure.

A request reaches its upstream as an exchange on a link (`hedge.proxy.link`), a shared connection that carries as many exchanges as its protocol does. What the protocol does for a link is a carrier: `hedge.proxy.h1` carries one exchange at a time and `hedge.proxy.h2` many. The policy in `hedge.service.proxy` sees only the exchange, and so does not know which it is. The connections of a worker stand in `hedge.proxy.links`, on a shelf for each upstream.

Retries are allowed only when request replay safety is known, or when the upstream says it never looked at the request. Body buffering is never silently enabled. Each upstream attempt receives a child deadline within the request deadline.

## Cache

Caching is an optional service layer with independent memory and disk stores. It implements HTTP cache semantics rather than path-based object reuse. Cache keys include the selected representation dimensions. Revalidation, stale policies, range handling, and authorization behavior are explicit.

One store (`hedge.cache.store`) serves every worker, and its three budgets
(entries, memory and disk) are the store's own. The index is divided into shards,
one for each worker, and a shard is a lock over part of the index and nothing
else, so their number decides how often workers wait for each other and changes
no limit. Only an entry nobody is reading can be evicted. Each shard keeps those
in the order they were last read and publishes how old its oldest is, so the
store evicts the oldest entry it has, whichever shard that is in. Memory is made
by evicting bodies in memory, and disk by evicting bodies on disk.

A body in memory is a chain of equal pieces (`hedge.cache.arena`). Pieces never
move, any free pieces make up a body, and freeing a body is one splice of its
chain. A recording therefore writes its body without a lock, and a reader needs
only its pin on the entry. No thread holds two of the store's locks at once, and
none is held while a body is copied, an entry is freed or the disk is asked for
anything.

A stale stored response with a validator adds a conditional field only for the
origin attempt and only when the client supplied no precondition. The field is
removed before response policy or recording observes the request. An origin 304
is consumed by the pre-commit interceptor. Forwardable fields present on the 304
replace the corresponding stored fields, absent fields remain, and qualified
private or no-cache fields are removed. The merged response must still satisfy
shared-cache storage policy before metadata and selecting dimensions change. The
unconditional client receives the refreshed stored representation, never the 304.

Every disk operation runs on one supervisor-owned store thread
(`hedge.cache.store_worker`), never on a serving worker. A serving worker
submits a `disk.Request` and parks the call on it. The store thread runs the
request and posts its completion to the submitter's wake queue through a small
locked inbox beside the queue's lock-free list, then wakes that worker's
`io_runtime`. The owner settles the completion on its own thread, so the wake
queue itself is still touched only by its worker, and the audit counts a parked
request as a registered wait. The queue is bounded by admission: a body read or
written in pieces is one admitted stream, admitted before its first request, so
a full queue is a refused admission its caller handles (a hit is served from the
origin, a recording skips the disk) and never a request refused midway. A disk
hit issues its first read before the response commits. Stop drains the queue
within the stop deadline and names what is still outstanding.

Transport and origin failures represented by 500, 502, 503, or 504 may be replaced
with the stale stored response only while its stale-if-error interval covers the
current age. A missing or expired interval leaves the failure response unchanged.

The cache serves one satisfiable byte range as 206. It deliberately does not build
multipart/byteranges for a request containing several ranges. Such a request gets
the complete stored representation as 200, which is the permitted full-response
choice and keeps multipart boundary generation out of the bounded cache reader.

When caching is disabled, composition does not allocate a layer, entry table, or
body arena and does not install a wrapper. It opens no cache root and starts no
worker or timer.

## Compression

Compression (`hedge.compress`) is an optional layer around a service, outside its cache, so the cache keeps the form the service made and answers ranges and conditions from it. The layer does not touch the request. It attaches a transformer to the call, which runs once when a response is about to be committed, after the cache's interceptor and after a recorder has seen the head. That covers every response, whether the service, the cache or an error made it. A service that did not ask gets its own handler back.

The transformer decides from the head, changes it, and puts a reader over the response's own body reader. Every protocol engine pulls that reader as it would the service's. It records what it reads before compressing it, flushes when the service's body has nothing more ready, and compresses at most 15 KiB each time the worker passes over its connections, so a long response does not hold up the others.

A content coding is a table of functions (`hedge.compress.coding`), and another one is another table in the list `hedge.compress` offers. The contract demands one thing: after a flush the encoder holds nothing its stream still needs. A stream can then go on with another encoder, or with none, in the coding's own form for bytes that are not compressed.

That is what the worker's store of encoders (`hedge.compress.store`) builds on. An encoder is lent to a stream while it makes progress and taken back when it stalls for a second. The store is charged to the worker's memory pool and has no fixed size.

## Web applications

Hosted applications receive only the common HTTP service exchange, through the handler contract, and a lifecycle the supervisor drives. Hedge supplies background tasks to them through the same contract (see [HOSTING.md](HOSTING.md#background-tasks)), and may supply configuration, secrets, storage and telemetry the same way.

Applications cannot reach listener or connection internals. A reload rebuilds the services that reach an application without restarting the application, and without invalidating exchanges already executing in the old generation. [Hosting applications](HOSTING.md) is the host contract.

## Configuration and reload

Configuration processing has four stages:

1. Parse source files and environment references.
2. Resolve names, files, secrets, addresses, and module selections.
3. Validate the complete graph and resource budgets.
4. Construct a sealed runtime generation.

Only the sealed generation is published. A failed reload leaves the current
generation untouched. Listener identity and socket configuration are
startup-owned, so a hot reload requires the exact active listener set and a
listener change requires a process restart.

## Certificate management

ACME is an optional control-plane subsystem. It owns one account and every
configured certificate, each with its own names, durable state and renewal
schedule, so one certificate's failure never holds another back. A listener's
TLS generation publishes its configured identities beside every managed
certificate installed into it, and a handshake selects among them by SNI. It
performs no work when it is not configured.

Every step is a step the serving loop takes: one outbound exchange at a time
per manager on the subsystem's own completion runtime, one protocol decision
per round, and every wait expressed as a wake time. Nothing in the path blocks
an accept or a request.

The authority is reached through mach-fetch's client (`fetch.client`), the one
hosted code uses, and verified for the URL's host against a configured anchor
bundle. Its name is looked up whenever a connection to it is opened, by a
resolver with a thread of its own, so an authority that moves is followed and a
lookup holds nothing up. Every client draws its TLS sessions from one bounded
table of mach-tls client sessions, which keeps secret-welded engine state out
of callback contexts and lets clients on different threads, and active and
superseded configuration generations, originate independently. A configured
cleartext origin remains available for a local conformance authority and is
never selected implicitly.

The subsystem does not own TLS credentials. It produces a verified chain and
its key material and reports that an installation is ready; the owner of the
credential generation installs it and rotates. A connection holds its
credential lease for its whole life, so a rotation publishes a new generation
for new connections without disturbing an established one, and the retired
generation stays alive until its last lease is released.

Challenge presentation is a provider contract. HTTP-01 is answered by the
server being validated, through a native route that serves only tokens a
presentation put there. DNS-01 is answered by a publisher the deployment
supplies. TLS-ALPN-01 presents an RFC 8737 certificate on a TLS listener.
Cleanup is owed exactly when presentation succeeded and runs exactly once
across success, failure, timeout, and cancellation.

Each TLS-ALPN-enabled listener owns one stable credential store. A presentation
publishes its one-shot generation into that vacant store. Cleanup withdraws it
immediately, so no later handshake can acquire it. If a validation connection
still holds the generation, the serving loop defers key destruction until that
exact lease is released, then reuses the same store for the next presentation.

## Graceful shutdown

Shutdown proceeds through explicit states:

1. Mark readiness false.
2. Stop accepting new connections.
3. Send protocol-specific graceful signals where available.
4. Allow active exchanges to finish within the drain deadline.
5. Cancel remaining exchanges.
6. Flush bounded telemetry queues.
7. Close resources and exit with a reasoned status.

HTTP/2 uses GOAWAY. HTTP/3 closes request acceptance through its control and QUIC state. HTTP/1.1 marks responses for connection close and stops reading new requests.

After the last downstream connection retires, transport-neutral service planes
quiesce while the listener network driver is still live. Their connect, body,
and close completions retain their owners until terminal settlement. Only then
may listener teardown destroy the shared driver and make pool storage reusable.

## Telemetry ownership

One process-owned telemetry runtime owns the log sink contract, fixed metric registry, health checks, trace propagation bound, administration credential, and administration handler. It is attached before listeners become ready and remains stable across route generations. Access and error events are observed at the common dispatch boundary, so HTTP/1, HTTP/2, public routes, and listener-owned services share one completion path. Events are encoded directly into a fixed record buffer. A direct sink completes within the call. A queued sink copies into a caller-bounded queue and reports enqueued, rejected, or dropped without waiting for space.

Metric series are registered against caller-owned storage. Tokens identify stable series, updates are atomic, and histogram samples commit bucket, count, and sum together. Rendering performs a sizing pass before writing so an undersized administration response cannot expose a partial metric document.

The administration handler has no public route access. Its listener identity is selected before virtual-host routing, and its bearer credential is resolved into bounded process-owned storage before the route plan is sealed. Metrics and state renderers retain independent contexts. Shutdown makes readiness false before listener drain, invokes the telemetry flush operation exactly once, and clears the credential after serving stops.

## Lightweight composition

The product remains lightweight through structural choices:

- no garbage collector or hidden task scheduler
- no global application registry
- fixed or bounded connection bookkeeping
- immutable shared configuration
- per-feature modules linked only when selected by the build
- streaming by default
- no mandatory cache, proxy, ACME, template, or framework layer
- direct handler path with no framework allocation
- one telemetry event construction per event

Lightweight is measured with idle memory, idle wakeups, binary sections, allocations per request, and latency distributions. It is not inferred from source line count.
