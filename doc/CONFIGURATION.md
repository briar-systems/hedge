# Configuration model

Hedge configuration describes desired server state. It does not contain imperative startup steps.

## Sources

The primary document is TOML. A deployment may provide explicit environment substitutions and secret providers.

Configuration accepts no arbitrary code. Application modules are build-time dependencies selected by the site artifact.

Includes use a top-level `include = ["base.toml"]` array. A relative path starts at the directory of the file that names it. Included documents are loaded before the including document and duplicate named objects are rejected. Missing sources and include cycles are configuration errors. A reload reads every included file again.

Other paths in a configuration, such as a certificate's or a `static` service's root, start at the directory hedge was started in, in an included file as well.

General string fields may use an exact `${ENV:NAME}` reference. Resolution is explicit through the loader's environment resolver. A missing value fails validation. `${ENV:NAME:-default}` takes the text after the first `:-` when `NAME` is unset or empty, so `address = "${ENV:LISTEN:-127.0.0.1:8000}"` serves where the platform sets `LISTEN` and on a plain local run alike. The default is literal text, and it may itself hold `:`. Secret values use the typed secret provider model below and are never interpolated into the general graph.

## Top-level model

```toml
[server]
name = "example"

[[listener]]
name = "public-tcp"
address = "[::]:443"
protocols = ["http/1.1", "h2"]
tls = "public"
backlog = 512
accept_depth = 16

[[listener]]
name = "edge"
address = "[::]:8443"
protocols = ["http/1.1", "h2"]
tls = "public"
proxy_protocol = "required"
trusted_peers = ["10.0.0.0/8"]

[tls.public]
identity = [
  { server_name = "example.com", certificate = "certs/example.pem", key = "certs/example.key" },
  { server_name = "*.example.com", certificate = "certs/wild.pem", key = "certs/wild.key" },
]
default = "example.com"

[host.example]
listener = "public-tcp"
names = ["example.com", "www.example.com", "*.cdn.example.com"]

[[route]]
name = "assets"
host = "example"
path = "/assets/**"
service = "assets"

[[route]]
name = "application"
host = "example"
path = "/**"
service = "application"

[service.assets]
kind = "static"
root = "./public"

[service.application]
kind = "application"
application = "site"
```

An `application` service names an application hosted in-process, which the embedding program registers before startup. Any framework's application is routed this way: its binding adapts it to hedge's handler and lifecycle contract, and the program registers it under that name in a `service.Applications` it owns and passes the registry as `composition.Options.applications`. [briar-systems/graft](https://github.com/briar-systems/graft) is the binding for laurel. Composition resolves every `application` service against that registry at startup and again at each reload, so the registry and every application in it must stay live and unchanged until `supervisor.stop` returns. The supervisor drives each registered application's lifecycle: it starts every application before any worker binds a listener, polls each one's readiness into the process's readiness check named after it, drains it toward the `drain_ms` deadline once shutdown begins, and stops it after the last worker has stopped, within `stop_ms`. A start or readiness that fails stops the process. The registry lives for the whole process, so a reload never restarts an application. A configuration that names an unregistered application fails with `no application is registered under this name`. Register an application with the request memory it needs (see [Request memory](#request-memory)). The contract a hosted application and its binding rely on is [Hosting applications](HOSTING.md).

Every worker is handed the same registry, so a registered application is entered by every worker at once. Its handler serves requests on several threads concurrently, with the same context pointer on each. hedge's side of that contract:

- A request belongs to one worker. Its state lives in that worker's request arena, and only that worker enters, suspends, resumes or abandons it. Nothing per request is shared between workers.
- After startup hedge only reads the registry and the handlers in it. A reload resolves every `application` service against the same registry again and writes nothing to it.
- The supervisor calls the application's lifecycle, from its own thread and never from a handler. The embedding program registers the application assembled and does not start, drain or stop it itself. [Hosting applications](HOSTING.md#the-lifecycle-hooks) states when each step runs.

What the application must synchronize is everything a request reaches that outlives it: its handlers' own state and whatever they change (an observer, a session store, a cache). Each worker reaches all of it at the same time, so it must be atomic or locked. A value written before `composition.start_process` and never after needs nothing.

A handler that waits on a request body parks rather than blocking (see [The handler contract](HOSTING.md#the-handler-contract)). A parked request holds its exchange and its request memory until it finishes, so a body that never arrives is bounded by the listener's request timeout rather than by the application.

The implemented schema accepts these top-level sections:

- `server` with bounded `limits`, `timeouts`, and feature selection
- `listener` arrays with `tcp`, `local` or `quic` transport and explicit
  protocol sets. A `quic` listener binds a UDP endpoint, becomes ready, and
  serves HTTP/3 to clients that select `h3` through ALPN inside QUIC
- named `tls`, `host`, `service`, `budget`, and `secret` tables
- named `application` tables, one for each hosted application that has a section of its own: the secrets it is granted and its settings
- direct `route` arrays or named `routes` groups
- bounded `telemetry` and isolated `admin` policy
- `cache` policy and `acme` certificate management

There is no limit on how many listeners, TLS policies, identities, hosts, names, routes, services, upstreams, budgets, secrets, applications and managed certificates a configuration has, or on how long a value is. It takes the memory it needs, and a reload gives that back once the last connection on the old configuration has closed. One that there is no memory for is refused with a diagnostic before anything is published.

### CONNECT routes

A route matches a request by its path, and so never matches a `CONNECT`, whose target is an authority (`host:port`) rather than a path. A route with `method = "CONNECT"` matches `CONNECT` requests by that authority instead, and only them:

```toml
[[route]]
name = "database"
host = "example"
method = "CONNECT"
authority = "db.internal:5432"
service = "tunnels"
```

`authority` is a pattern with the rules a host's names follow: an exact `host:port`, a `*.suffix` wildcard, or `*` for any authority, each with or without a port. A pattern without a port matches every port. The most specific pattern that matches wins. The route's host names its budget and scopes its name, but its names do not apply, since the authority is what the request asked for. A `CONNECT` route without a `name` is named after its authority. A `CONNECT` that no route matches is answered `404`, and a request of any other method never matches a `CONNECT` route. The configuration is refused when a route names an `authority` without `method = "CONNECT"`, a `CONNECT` route has no `authority` or also names a `path`, or `method` has any other value. The service behind a `CONNECT` route takes the connection over with a `2xx` (see [Upgrades](HOSTING.md#upgrades)).

## Workers

hedge runs a supervisor and one worker per CPU. The supervisor takes the
signals, reloads the configuration, drives ACME and maintains the TLS policies.
Each worker serves connections on a thread of its own, with its own io runtime,
listeners, timers, buffer pool and proxy pools.

```toml
[server]
name = "example"
workers = 8
pin_workers = true
```

- `server.workers` is how many workers serve. It defaults to one per CPU the
  process may run on, and a process runs at most 256.
- `server.pin_workers` pins worker `i` to the `i`th CPU the process may run on.
  It defaults to true. Where pinning is unsupported or refused, the workers run
  unpinned and startup says so once. A single worker is never pinned.
- Both are fixed at startup, so a reload that changes either is refused.

How connections reach the workers depends on what the platform can do:

- On Linux every worker binds its own socket for each TCP listener with
  `SO_REUSEPORT`, and the kernel spreads connections across them.
- Elsewhere, and for local listeners, the first worker accepts and hands each
  connection to the least loaded worker serving the same configuration. A
  worker whose queue of handed connections is full is passed over, and the
  first worker serves the connection itself. With more than one worker,
  `hedge_handoff_served_total{worker}` counts the connections each worker
  served from such a listener, and `hedge_handoff_kept_total` those the first
  worker served itself because the chosen worker's queue was full.
- Every worker binds its own socket for each QUIC listener with `SO_REUSEPORT`
  on Linux and darwin, and a datagram reaches the worker that owns its
  connection by the connection ID hedge minted for it, whichever socket
  received it. On darwin the last socket bound receives every datagram, so
  most are handed to another worker there. On Windows the first worker serves
  QUIC alone (#149).

The caps stay process-wide. `max_connections`, `max_handshakes` and every
budget's `concurrency` and `memory_bytes` are held as per-worker allowances
drawn in batches from one shared pool, so the total never exceeds the cap. A
worker can refuse while another holds allowance it is not using, which is
bounded by the worker count times the batch. The per-peer caps are counted
across every worker. The memory of connections is drawn from one pool too,
whether `server.limits.memory_bytes` says how large it is or the host does.

## TLS policies

A `tls` policy names the credentials one listener serves. The single-pair form
sets `certificate` and `key` to PEM paths, with an optional `server_name`; the
`identity` form is a table array of the same three keys and is what a listener
serving several names uses. `default` names the identity a client reaches when
its server name matches none of them. Omitting `default` is a policy decision,
not an oversight: an unmatched server name is then refused with
`unrecognized_name` rather than served somebody else's certificate.

A `key` file is refused when group or other can read it, and startup fails with
a diagnostic naming the file: restrict it with `chmod 600`. The same rule holds
for every key file hedge reads, QUIC key files and the ACME store included.
Windows is not checked, since it has no such mode.

`client_auth` requires and verifies a client certificate against `client_trust`.
That file may hold any number of authorities, and a `certificate` file a chain of any
length. A handshake holds the chain in memory while it sends it, so one that
`server.limits.connection_memory_bytes` cannot hold is refused at the start. TLS
clients commonly take no more than 10 to 16 certificates. A client's own chain may be
about 14 KB, or as long as the listener's where that is longer.

Session resumption is disabled unless the policy contains a `resumption` table:

```toml
[tls.public.resumption]
key_lifetime_seconds = 3600
retirement_overlap_seconds = 1800
ticket_lifetime_seconds = 7200
replay = "single_use"
tickets_per_connection = 2
```

All three durations are positive seconds bounded at seven days, and one
connection may receive between one and four tickets. The retirement overlap may
span at most three key lifetimes, because the bounded four-key ring owns one
current key and at most three retired keys. A sealing key rotates before the
first handshake after its lifetime and remains usable only for the configured
retirement overlap. A ticket is usable for the shorter of its own lifetime and
the opening life of the key that sealed it.

`replay` is `permissive` or `single_use`. The default inside an enabled table is
`permissive`: Hedge implements no early data, so presenting a ticket cannot
replay an HTTP request, and allowing reuse matches common TLS client behavior.
`single_use` instead admits one presentation in a bounded 512-entry window. A
second presentation falls back to a full authenticated handshake rather than
failing the connection. The other defaults are the values in the example.

Each secure listener publishes its own immutable credential generation, and its
ALPN offer is that listener's protocol set in the listener's own order, so two
listeners sharing one certificate but serving different protocols do not share
one published generation. A connection pins the generation it handshook under
for its whole life, so rotation reaches new connections without disturbing
established ones.

Certificate material comes from files. Credentials obtained at runtime are not
expressible in this schema yet.

## The PROXY protocol

`proxy_protocol` is `off`, `optional`, or `required`. Decoding is only ever
believed from a peer named in `trusted_peers`, which takes IP addresses or CIDR
prefixes; a header from any other peer is refused rather than believed, because
believing it would let any client assert an arbitrary source address to every
policy downstream. Decoding without a trusted peer is a configuration error.

A decoded peer replaces the observed one for request metadata, so logging,
routing, and forwarded headers all name the same client. Both the v1 text and v2
binary forms are accepted, and a malformed header closes the connection rather
than being read as the start of a request.

`trusted_peers` also decides which clients may speak for another through
request fields. A `proxy` service passes a request's `Forwarded`, `X-Real-IP`
and every `X-Forwarded-*` field to its upstream only when the peer that wrote
the request is trusted: its socket address is in `trusted_peers` and no PROXY
header replaced it. A decoded PROXY peer is never trusted this way, because the
header vouches for the client's address and not for the fields the client
writes. From any other peer those fields are dropped, and the upstream sees
only hedge's own `Forwarded` element, `for="<peer>";proto=<scheme>;host="<host>"`.
From a trusted peer they pass unchanged and hedge's element follows them,
extending the chain. hedge writes no `X-Forwarded-*` field of its own. A QUIC
listener trusts no peer, so HTTP/3 requests always have their forwarding fields
dropped. A listener that only fronts an HTTP proxy can name it in
`trusted_peers` with `proxy_protocol` left `off`.

Each listener configures a native `backlog` and a pre-submitted `accept_depth`. Defaults are 256 and 8. Backlog is limited to the native signed 32-bit range. Each worker keeps `accept_depth` accepts pending on a listener it accepts from, and each takes about 200 bytes. Process-wide connection and per-peer limits come from `server.limits` and are reloadable.

A QUIC listener sizes its UDP socket's buffers with `receive_buffer_bytes` and `send_buffer_bytes`. When they are absent it asks for 4 MiB to receive and 1 MiB to send, because the kernel default (212 KiB on Linux, about 166 full-size datagrams) overflows under a burst of handshakes, and every dropped Initial costs a client a retransmission timeout. The kernel decides what it grants: Linux doubles the request and caps it at `net.core.rmem_max` and `net.core.wmem_max`. So hedge reads the size back and logs both at startup, as `hedge: socket buffers <listener> receive <granted> (asked <requested>) send <granted> (asked <requested>)`. If the granted size is well below the request, raise those sysctls. Either key on a TCP or local listener is a configuration error, as are zero and sizes past the native signed 32-bit range. Changing either needs a restart, like `backlog`, because the size is applied when the socket is bound.

A new QUIC client is served at once, and its handshake takes one round trip. A Retry would first make it prove its address, at the cost of a second one. `retry` decides when a listener asks for that. With `"loaded"`, the default, it asks while the server is short of something that forged addresses could use up:

- Clients that proved no address hold a quarter of `max_handshakes` already, or one address holds an eighth of that quarter. By default that is 64 together and 8 for one address.
- `max_handshakes` or `max_connections` is reached, or the memory for one more connection is not there.

A worker that asked one client asks every client for the next second. A server with `max_handshakes` below 4 always asks. With `"always"` every client without a valid token gets a Retry. A client is never sent more than three times what it sent until its address is proved, either way. The key is refused on TCP and local listeners, and a reload applies a changed value.

A QUIC listener remembers the nonce of every Retry token it accepts until the token's age passes, so that a replayed token is refused. `max_retry_replay` bounds how many it remembers, 65536 by default. Each remembered nonce costs roughly 120 to 150 bytes in the listener's replay store, so the default bounds the store near 10 MiB. A reload briefly holds two stores, one for the outgoing generation and one for the new. While the store is full, an Initial carrying a Retry token is dropped rather than refused, and the client's retransmission is admitted once older nonces expire. Each such drop counts in `hedge_quic_retry_replay_full_total`. The key is refused on TCP and local listeners, and so is zero. A reload applies a changed value to the connections that arrive afterwards.

A QUIC listener draws its keys at random when the process starts: the key its connection IDs are encrypted under, the stateless reset key, and the Retry and NEW_TOKEN key. Every reload rotates them. So no other process can open what it minted, and a restart forgets them. To run several hosts behind one load balancer that routes QUIC by connection ID (QUIC-LB), or to keep connection IDs and tokens across a restart, give the listener a key file with `quic_keys = "<path>"`, plus a `quic_host_id` that differs per host.

The key file is text, one record per line, keys in hex. hedge reads it at start and again on every reload, and never writes it:

```
current 2
codepoint 1 host_id_length 1 cid <32 hex> reset <64 hex>
codepoint 2 host_id_length 1 cid <32 hex> reset <64 hex>
token <generation> <64 hex>
token_previous <generation> <64 hex>
```

- A codepoint is 0 to 6 (QUIC-LB's config rotation bits, with 7 reserved as unroutable). Each has a CID key, a stateless reset key, and the length of the host ID its connection IDs carry, 0 to 2 octets. `current` names the codepoint new connection IDs are minted under.
- `token` is the Retry and NEW_TOKEN key, and `token_previous` is the one before it, which still opens tokens. Each carries its generation, because the generation is sealed into every token. Generations are positive, and `token`'s is greater than `token_previous`'s. `token_previous` may be left out.
- `quic_host_id` must fit the host ID length of every codepoint in the file, so it is 0 when every length is 0. The QUIC-LB server ID is the host ID followed by the worker, which takes one octet, and two in a process of more than 256 workers.
- To rotate, add a codepoint and make it `current`, then drop the old one on a later reload. A codepoint that leaves the file keeps decoding until no connection holds it and its Retries have expired, as a rotation without a file does. To rotate the token key, move `token` to `token_previous` and add a new `token` with a higher generation.
- The file is refused if it is malformed, defines a codepoint twice, names a `current` it does not define, orders its token generations wrongly, or can be read by group or other. A reload also refuses a file that changes the keys of a codepoint still keyed, or the key of a token generation still held, because that would orphan every connection ID or token minted under it. To re-key, move to a retired codepoint or a new generation.
- At start a refused file is a configuration error. On reload the listener keeps its keys, and hedge logs `hedge: reload kept the QUIC keys of listener <name>, <reason>`.
- `quic_keys` and `quic_host_id` are refused on TCP and local listeners, and `quic_host_id` without `quic_keys`. Changing either needs a restart.

Clients begin over TCP and try HTTP/3 once they are told of it. So a response over HTTP/1.1 or HTTP/2 with TLS carries `alt-svc: h3=":<port>"; ma=86400` when a host on a QUIC listener has the name it was asked under. For a site on both, give each listener a host with the site's names. The routes need only one of them. A service's own `alt-svc` is left as it is, and so is an upstream's.

- `advertise_port` is the port clients reach the QUIC listener at, when that differs from the one in `address`, as it does behind a port forward. An address with port 0 is not advertised without it.
- `advertise = false` keeps a QUIC listener to itself.
- Both are refused on TCP and local listeners, and a reload applies a changed value.

`server.limits.max_connections` is optional and absent by default. For TCP and
local listeners, connection storage grows with what is actually connected, so
leaving it out does not mean an unbounded server: it means the ceiling is the
descriptor table and the memory the allocator will give, rather than a number
an operator has to guess and then keep raising. Setting it makes it a policy
cap on every transport, and admission refuses past it exactly as a preallocated
pool did. A value of zero is a configuration error, not a way to spell no
limit, and is reported rather than accepted.

QUIC listeners grow the same way. A QUIC connection's record, its assembly and
TLS storage, its HTTP/3 session, its routes, its timer and any initial packet
queued for it are all claimed as the connection is admitted and given back when
it retires, so a server with a QUIC listener and no configured
`max_connections` is no more capped on HTTP/3 than it is on TCP, and an idle
QUIC listener holds none of that storage.

What bounds a server without a limit is the memory it may use, see
[Connection memory](#connection-memory). A connection there is no memory for is
refused, not stalled and not crashed. Which layer refuses decides what the
client sees. When the listener cannot grow its pool the accepted socket is
closed abortively and the admission lease it took is returned, so the peer sees
a reset rather than a hang. When the listener admitted it but the serving pool
cannot grow, the connection is closed the same way and counted as rejected.
Storage already held by live connections is never disturbed to make room, so a
refusal costs the connection that arrived and nothing that is already being
served.

`server.limits.max_connections_per_peer` is absent by default too. When it is
set it is charged against the address the transport reported when the connection
was accepted, which is before any PROXY header has been read. On a listener that
decodes the PROXY protocol that address is the hop rather than the client, so
every connection arriving through one load balancer, reverse proxy or NAT shares
a single peer's allowance. Size this bound for the topology in front of the
listener, not for the clients behind it. Charging it against the decoded source
instead is #78.

Both limits are reloadable. Neither sizes any storage, so a reload retunes them
like any other policy value. Lowering one below what is already connected stops
new admissions rather than evicting connections that are already being served.

`server.limits.max_handshakes` bounds the QUIC connections the process holds
admitted but not yet established. It is always set: the default is 256, and the
value in force is logged at startup. Past it, a token-bearing Initial waits in
the pending queue in arrival order and takes a slot when a handshake completes
or fails. The worker takes one unit of handshake work per turn and reads its
sockets between the Retries it sends, so a burst is read from the socket at
read speed rather than at the rate the crypto allows: an Initial the socket
delivered is held in the worker's own arrival queue, one socket buffer's worth
of them per listener, until its turn to be validated. Past that the queue
gives up, in order, a duplicate of a datagram it already holds, a version
negotiation, a first flight the server has not answered, and only then a
token-bearing Initial: a client that has answered a Retry has paid a round trip
and the server a token, so a full queue drops a first flight to hold its token
Initial rather than the other way round. The drop is counted in
`hedge_quic_arrivals_dropped_total{class}` (`token`, `untoken`, `other`,
`duplicate`) for the client's retransmission to carry. An Initial waits under its own `handshake_ms` deadline, which
counts from arrival whether it waits or not. One that the queue ahead of it
would carry past that deadline, at the cost per handshake the worker is
measuring, is turned away on arrival rather than started late, and so is one
whose turn comes with no time left. The refusal is a stateless
`CONNECTION_CLOSE` with `CONNECTION_REFUSED` under the Initial keys, so the
client learns within one round trip and can move on rather than retransmit
into its own timeout.
`server.limits.max_handshakes_per_peer` is absent by default and stops one
address holding the whole bound. Both are reloadable, and neither sizes
storage. Retries, version negotiation and established connections do not count
against them. The admission series are `hedge_quic_handshakes_in_flight`,
`hedge_quic_handshake_service_ns` (the running worker cost per handshake the
deadline rule charges for the work ahead of an Initial),
`hedge_quic_handshake_finish_ns` (the running wall time a promoted handshake
takes to reach established, which the rule requires a record to have left at
its turn, so none is promoted only to expire),
`hedge_quic_handshakes_deferred_total`, `hedge_quic_handshakes_promoted_total`,
`hedge_quic_handshakes_completed_total` (promoted handshakes that reached
established, so promoted minus completed minus in flight is what ended early),
`hedge_quic_handshakes_dropped_total`, `hedge_quic_handshakes_refused_total`
and `hedge_quic_handshakes_expired_total` (promoted handshakes that ended on
their own deadline, crypto spent and the client told nothing),
and `hedge_quic_retries_dropped_total` counts the Retries a pump dropped at its
stateless send ceiling.
`hedge_quic_connections` is a gauge of the QUIC connections the server holds,
from admission until the record is released, which for a connection the peer
closed is after its draining period.
`hedge_quic_datagrams_received_total` counts the datagrams the QUIC sockets
read, `hedge_quic_forwarded_total{direction}` (`out`, `in`) those handed to and
taken from another worker because their connection lives there, and
`hedge_quic_forward_dropped_total{reason}` (`ring_full`, `slab_full`,
`stopped`) those dropped on the way, for the client's retransmission to carry.
`hedge_quic_unroutable_total` counts datagrams whose connection ID names no
connection a worker holds, such as one for a connection already released.
`hedge_quic_stateless_resets_total{outcome}` (`sent`, `limited`) counts the
stateless resets a worker sent for such a datagram, and those its rate limit
held back.
`hedge_timers_claimed` and `hedge_timers_armed` are gauges of the worker's
timing wheel: the entries a connection or plane has claimed, and those with a
deadline armed, reported once per loop turn.
`hedge_tunnels_open` is a gauge of the upgraded connections and streams, those a
hosted application runs and the WebSockets a proxy relays. `hedge_tunnels_total` counts
those opened, and `hedge_tunnels_abandoned_total` those hedge cut while their
owner still ran them: at `tunnel_ms`, at a drain deadline, or when the
connection failed.

`server.limits.max_pipeline_depth` is how many HTTP/1.1 requests hedge reads from one
connection before it has answered the first, 2 by default. A client may send any number
at once: hedge answers one at a time, and what it has not read waits. So a higher value
gains little. Each request read takes its memory, and past 2 a connection also holds
about 1 KiB for each it may read.

`server.limits.max_body_bytes` is the longest request body a service may read, 16 MiB
by default. A service may have its own, higher or lower, and 0 is none:

```toml
[service.uploads]
kind = "proxy"
upstream = "127.0.0.1:9000"
max_body_bytes = 5368709120

[service.calls]
kind = "proxy"
upstream = "127.0.0.1:9001"
upstream_protocol = "h2"
max_body_bytes = 0
```

A request that declares more is answered with 413 before its service sees it, and one
that grows past it while the proxy forwards it gets 413 as well, over HTTP/1.1, HTTP/2
and HTTP/3. A request with no route is answered 404 whatever it declares. Responses have
no such limit.

`server.limits.max_header_bytes` is how long the names and values of a request's
fields may be together, 32768 by default, and `server.limits.max_header_count` how
many there may be, 128 by default. They hold for HTTP/1.1, HTTP/2 and HTTP/3 alike,
and one field may take all of the bytes. Over HTTP/2 and HTTP/3 the request line
counts as well, and each field counts as 32 bytes more than it is, which is how both
protocols measure a head. A request past a limit is answered with 431, or with 414
when its target is longer than `server.limits.max_target_bytes`, 8192 by default. HTTP/1.1 then closes the connection, and
HTTP/2 and HTTP/3 keep it. A head more than about twice as long as the limit ends an
HTTP/2 connection, and resets its stream over HTTP/3.

`server.limits.max_response_header_bytes` and `server.limits.max_response_header_count`
are the same for a response, 32768 and 128 by default and the same over every version.
They are apart from a request's because they guard against something else: a request
comes from anyone, and a response from an upstream you chose. The fields hedge adds
itself, such as `date`, are not held against them. A request whose upstream answers with
a head past either limit gets 502 and the connection stays open. The failure counts
against the upstream, and the log says which limit it was: an error with
`code = "response_head_refused"`, the route and the `limit`.

Most heads are short, so an HTTP/2 or HTTP/3 stream starts with room for a request's of
4 KiB, and a request over any version with room for a response's of 4 KiB or more. A
longer one borrows what it needs until it is done with. The same code is logged, without
a `limit`, when a connection has no memory for a response's head or its client says that
it takes none that long, and the client gets 502. Past 32 fields a response also takes 40
bytes a field of the request's memory, so a much larger `max_response_header_count` may
call for more `call_memory_bytes`.

## Request memory

Each request gets its own memory, which the services that handle it allocate from.
That memory is not reserved in advance. It is claimed in chunks of at least 16 KiB
as the request asks for it, and every chunk is returned for reuse when the request
settles, so an idle connection holds none and a request holds only what it used.

What bounds a request is how many bytes of chunk it may hold:

- `server.limits.call_memory_bytes` is the bound for every request until a route
  is selected, and for any service that does not say otherwise. It defaults to
  32768 (32 KiB).
- A registered application declares what it needs when it is registered, as the
  last argument to `service.register_application`. An `application` service uses that
  declaration instead of the server bound.
- `service.<name>.memory_bytes` overrides both, for a service whose needs depend
  on how it is configured.

Every bound must be at least 16384 (16 KiB), the smallest chunk. A request
budget's `memory_bytes` is charged this bound, not what the request goes on to use,
because the charge is taken before the handler runs.

A request that runs out is not silent. The allocation that failed is refused, and
the service answers however it answers a failed allocation. The request is then
logged as an error with `code = "memory_exhausted"`, naming the route and the
bound it hit, and `hedge_request_memory_refusals_total` counts it.

## Connection memory

Every buffer a connection uses comes from its worker's buffer pool: TLS records,
read and write buffers, and each request's parsed head. Nothing is reserved per
connection up front, and a pool grows with what its connections borrow. A
connection opens an account on the pool with a budget, and borrows against it as
it needs memory. All workers' pools draw on one ceiling, so a busy worker has the
room the others leave.

- `server.limits.memory_bytes` is the most all connections may hold together. It
  is absent by default, and then nothing is fixed: hedge asks the host how much
  memory is available, asks again as it grows, and refuses new connections only
  when the machine or its container is nearly out. It leaves a 16th of the memory
  there is, and 512 MiB at most, and new connections are refused at twice that so
  that open ones can finish. A container's memory limit counts, and so do the
  limits around it, but not a cgroup's `memory.high`, which slows a process down and
  refuses it nothing. Set `memory_bytes` to hold hedge to less, or where the host
  does not say what it has, which hedge prints as it starts. hedge then goes by
  that number alone. A reload may change it.
- `server.limits.connection_memory_bytes` is the most one connection may hold on
  any protocol, QUIC's own buffers included. Without it a connection may hold 16
  MiB, or where `memory_bytes` is set a 16th of that, and at least 2 MiB as far as
  it goes. Few connections use even their share, which is about 0.8 MiB with the
  default limits: what a connection's fixed lanes need and ten requests of the
  protocol that needs most for one. The cap bounds what a client that takes all it
  is offered keeps from the others.
- `server.limits.max_concurrent_streams` is how many HTTP/2 or HTTP/3 requests a
  client may have at once on one connection, 100 by default. It is a limit and not a
  reservation: a connection borrows a stream's memory when the stream opens and
  returns it when it ends. hedge never offers more streams than the connection's
  memory funds, about 44 KiB for each over HTTP/2 and 77 KiB over HTTP/3, the
  transport's part included, so set `connection_memory_bytes` with a much higher
  value. The HTTP/2 library keeps at most 131072, and the QUIC library 1018.

A connection that may hold 2 MiB funds about 33 requests over HTTP/2 and 11 over
HTTP/3.

A connection's budget is split into lanes:

- the TLS lane gets 103 KiB, for record and handshake buffers: up to four records
  written at once, and one read. On a QUIC connection it gets 65 KiB, for the
  handshake alone. It is wider during a handshake that sends more than about 14 KB of
  certificates, by what they need.
- the I/O lane gets 96 KiB, for the read and write buffers of whichever protocol
  engine runs, and more when the HTTP/2 streams offered need it for their
  records (356 KiB at 100). An idle HTTP/3 connection holds about 4 KiB of it. The buffers for
  the client's control and QPACK streams, and the QPACK table, are held only while
  there is something in them.
- the request lane gets the rest, for per-request memory such as a parsed HTTP/1
  head (target, fields and trailers) or an HTTP/2 or HTTP/3 stream. The streams
  offered leave room for one of them to have the longest head allowed.
- the receive lane holds what has arrived and is not yet read, up to a 16th of the
  connection's memory: stream data on a QUIC connection, and request bodies over
  HTTP/2. It covers at least 64 KiB of data, and 1 MiB by default. A TCP connection too small
  for that has less, or none, and then one slow upload over HTTP/2 holds up the
  connection's other requests.
- a QUIC connection also has a send lane, for what is sent and not yet
  acknowledged, up to an eighth of the connection's memory and at least 64 KiB.
  The transfers of a connection have no more than that on their way at once, 2 MiB by
  default. The QUIC library allows about 8 MiB, and 512 KiB for each request. Both of its lanes have room to keep track of every stream offered.

A service that compresses its responses needs about 320 KiB for each one it is compressing
at the moment, which is more than a request's own memory. That comes from the same
pool, but from an account of the worker's and not the connection's, and there is no
fixed number of them. A worker makes one when it needs one, uses it for one
response after another, and gives it back when it was not needed for 10 seconds, or at
once when memory runs short. One is only made while the pool would also let a new
connection in, and without one a response is sent uncompressed. A response that made no
progress for a second, because its client reads slowly or its service has nothing to
send, gives its own up to the others. It takes one again when it goes on, and compresses
a little worse for it. If there is none by then, the rest of it is sent uncompressed
inside the gzip stream. Beside that, a response being compressed holds about 8 KiB until it ends.
`hedge_memory_held_bytes` counts all of it under the `request` lane.

Loading fails when `connection_memory_bytes` cannot fund both fixed lanes and one
request with the longest head allowed, answered with the longest one allowed. With the
default limits that takes 523 KiB, and 940 KiB when a listener serves QUIC. It also fails when a configured
`memory_bytes` is smaller than one connection's share, or when `max_connections` shares would exceed it.

When memory runs short, hedge sheds load on purpose, so the connections it
already serves can finish:

- Before new connections have to be refused, those that only wait for their clients
  are closed to make room, the ones that have waited longest first. A connection
  waits from when it is accepted until it has sent a whole request, and again once
  it is answered. One that has waited less than half a second is left alone, and so
  is a QUIC handshake, which has a deadline of its own. HTTP/2 and HTTP/3 clients
  are sent GOAWAY. This happens only while clients ask to be let in, whatever else
  on the host uses its memory.
- Where that doesn't free enough, the requests whose clients are the slowest are ended,
  the slowest first and none whose client is faster than all of them are on the whole. A
  client's speed is the bytes of the request's body it sent, or of the answer it took,
  over the time in which it was the one waited for. Time that the service, an upstream or
  the disk takes doesn't count, neither does a stream with nothing to send, and a
  WebSocket isn't judged at all. A client has to have been waited for half a second before
  it is. Requests that share a connection share its time, so taking many answers at once
  does not make a client slow, and leaving one of them aside does. Over HTTP/2 and HTTP/3
  one stream is reset where that frees enough, and otherwise the connection is closed with
  everything on it.
- A new connection is admitted only while it leaves an eighth of `memory_bytes`,
  or what is said above of the host's memory. The rest is headroom for open
  connections. A refused TCP connection is closed, and a refused QUIC one is told
  CONNECTION_REFUSED. Neither waits for memory.
- On an open connection, HTTP/2 refuses a new stream with REFUSED_STREAM and
  HTTP/3 with REQUEST_REJECTED, at once. The connection and its other streams go
  on, and a client may send the request again.
- An open connection that finds no memory with no request in flight is closed at
  once, whether for its handshake or its next request.
- One with a request in flight waits, so what it has started can finish, and is
  closed after `server.timeouts.header_ms`.

`hedge_memory_held_bytes`, `hedge_memory_refusals_total` and
`hedge_memory_timeouts_total` report each lane, labelled `lane`.
`hedge_connections_closed_memory_total` counts the waiting connections closed to
make room and `hedge_connections_refused_memory_total` the refused ones, TCP and
QUIC. `hedge_requests_closed_memory_total` counts the requests ended because their
clients were slow, with those that shared a connection with one. While a worker
refuses or ends requests, it logs a `memory_exhausted` error at most once a second,
with the `connections` and `requests` it refused since the last one and the
`closed_requests` it ended. Each of those is also logged as a failed request with
`code = "memory_exhausted"`.
`memory_bytes` in it is the most hedge could come to use, as configured or as the
host says.

## Request timeouts

`server.timeouts.request_ms` is how long a request may stand still, 30000 by default
(30 seconds), and not how long it may take. Its time starts again whenever some of its
body arrives and whenever its client takes some of its answer. So a long download, a slow
upload or a stream goes on for as long as something of it moves, and one that has stopped
is ended. It is the same for files, cached and compressed answers, applications and proxied
requests, over HTTP/1.1, HTTP/2 and HTTP/3.

- What counts is what moves of the request itself. Other requests on its connection, pings
  and window updates do not, and neither does an upload that nobody reads once there is no
  more room for it.
- What an upstream takes of a request counts as well.
- A request that waits for its service to answer moves nothing, so it has `request_ms` for
  that. A `proxy` service then answers 504, or 408 where the client was to send more. Any
  other ends its stream, or over HTTP/1.1 its connection, and so does an answer that has
  begun.

A service may have a time of its own, and 0 is none. That is what a stream needs that is
silent for long, such as server-sent events or a gRPC call that waits for news:

```toml
[service.events]
kind = "proxy"
upstream = "127.0.0.1:9000"
request_ms = 0
```

With `request_ms = 0` a body that doesn't state its length may be silent for as long as its
client likes, and hedge doesn't take that for a slow client when
[memory runs short](#connection-memory). A body with a `content-length` still has to come,
and a client that doesn't take what there is of its answer is slow whatever the service's
time is.

Three more settings of a service limit what `request_ms` leaves open. None is set by
default, and 0 is none:

```toml
[service.upload]
kind = "proxy"
upstream = "127.0.0.1:9001"
total_ms = 600000
min_body_bytes_per_second = 1000
min_response_bytes_per_second = 1000
```

- `total_ms` is the longest that a whole request may take, from when its head has arrived
  until the last of its answer has left. It counts whatever moves, so it also cuts a
  download, an event stream or a gRPC call that is going well once that time is over. Set
  it on a service that streams only if its streams are to be started again that often.
- `min_body_bytes_per_second` is how fast a client has to send the body of a request, and
  `min_response_bytes_per_second` how fast it has to take the answer. Each is judged by all
  that has moved over all the time in which hedge waited for the client, and not before
  that is a second. Time in which the service, an upstream or the disk is waited for does
  not count, and neither does a stream with nothing to send. Requests that share a
  connection share the time, so a client is not slow for asking for much at once. With
  `request_ms = 0` a body that does not state its length may be silent, so
  `min_body_bytes_per_second` does not hold for it.

A request past one of them ends as one past `request_ms` does. A `proxy` service still
answers where it has not begun to: 408 where the client was to send more, and otherwise 504.
The log names the request that was cut with `code = "total_time"` or `"client_too_slow"`,
and neither counts as a failure of the upstream that was answering. They do not hold for a
WebSocket or another tunnel, which has `tunnel_ms`.

A connection to an upstream that is not made, or over HTTP/2 not spoken on, within
`server.timeouts.handshake_ms` is given up whatever the service's time is.

`server.timeouts.write_ms`, 30000 by default, is how long a write to a client may wait
without the client taking any of what is on its way to it. The connection is then closed,
with all requests on it. It holds for a service without a time of its own too. A tunnel
has `tunnel_ms` in its place.

A server's host takes an answer in long before a slow client has it, so hedge asks the host
how much of it the client took, a few times at growing intervals while there is some on its
way. A client that is slow is never cut for that, and one that has stopped may be cut late
by up to a quarter of the time. On Windows, and on a listener with `transport = "local"`, the host does
not say. There only an ended write counts, so a client needs to take what the host holds for
it, up to a few megabytes, within the time. What a client has received and not yet used
counts as taken everywhere.

## Budgets

A named `budget` carries four bounds, and a listener that names one is held to
all of them:

- `concurrency` is how many connections it may serve at once
- `queue` is how many more may be accepted and made to wait for a turn
- `timeout_ms` is how long one of those may wait before it is closed
- `memory_bytes` is how many bytes the work may hold at once

A budget is charged before the work it authorises and released exactly once when
that work ends, so admitting something and then finding there is no room for it
cannot happen. A connection holding a place in a queue is accepted but not
served: that is what makes the queue a queue rather than a label. A charge larger
than the whole budget is refused rather than queued, because no amount of other
work finishing would make room for it.

A seam with no budget configured is not a seam with a budget of zero. It is
admitted without accounting.

A route is charged against the most specific budget that names it: its own,
otherwise the budget of the service it dispatches to, otherwise the budget of its
virtual host. The charge is taken after the route is selected and before the
handler runs, and a request refused for want of budget is answered
`503 Service Unavailable` rather than dropped. A proxy service that names a
budget also bounds the requests it may have in flight to its upstreams by that
budget's concurrency.

## Shutdown

Shutdown runs one ordered sequence: readiness goes false, the listeners stop
accepting, each protocol engine is asked to close gracefully — HTTP/2 sends
GOAWAY, HTTP/1 marks its responses for close and stops reading — exchanges
already in flight are given until the `drain_ms` deadline to finish, whatever
remains is cancelled, telemetry is flushed, and the resources are released last.

An HTTP/1 or HTTP/2 connection closing in order, at a drain or at any other
close, lingers after its last response: it shuts its write side, then reads and
discards what the client still sends until the client closes, 1 MiB has arrived,
or the client has sent nothing for `server.timeouts.linger_ms` (default 5000, 5
seconds; 0 for none). A client that keeps sending is let go after
`keep_alive_ms` at the latest. Closing over unread input would have the client's
stack reset the connection under a response it had not read yet, and an HTTP/2
client sends window updates for as long as it reads. A drain waits for a
lingering connection like any other, so a client that keeps an idle connection
open without reading it holds the drain for `linger_ms`.

An HTTP/3 connection closes in order once the client has acknowledged everything
it was sent, and then gives it up to `linger_ms` to close first. Some clients
drop what they have not read yet when the server closes, and nothing tells the
server how far a client has read.

Every hosted application drains alongside the workers, toward the same
deadline, and is stopped once the last worker has.

A connection or a stream a hosted application upgraded is told the drain began and when its
deadline is, and ends on its owner's terms, a WebSocket with a close for
instance, until then. A WebSocket a proxy relays goes on meanwhile. Either is
cut at the deadline like any other, and a reload drains the upgraded connections
and streams of the generation it supersedes the same way. An HTTP/2 or HTTP/3 connection
takes no new requests during a drain, and stays open until its last stream has ended. While it runs,
`server.timeouts.tunnel_ms` (default 60000, 60 seconds; 0 for none) cuts one
whose bytes have stood still in both directions for that long. Bytes stand still
when neither side sends any and neither takes any of what is there for it, so a side
that reads slowly keeps its tunnel.

The exit status reports which of those happened. A clean drain exits 0. A drain
whose deadline passed with exchanges or a hosted application's drain still
running exits 75 and names how many were abandoned, because that is not a clean
shutdown even though it is a complete one. A step of the sequence failing exits 70 and names the step.

Cancelling closes each remaining connection, and the stop waits for those closes
under `server.timeouts.stop_ms` (default 10000, 10 seconds). The deadline
starts when the wait does and starts again each time a connection closes, so a
stop with many connections only fails if none closes for that long. When it passes, the stop gives up
rather than waiting on a close that never finishes. The process exits 70 and
prints each TCP connection still open with what its close waits on, and how many
QUIC connections are still open. The same deadline bounds the wait for the
service planes to quiesce and for the QUIC runtime's release.

`SIGHUP` reloads the routing graph. The configuration is re-read, validated and
sealed into a second generation, a new plan is compiled beside the running one,
and connections accepted after it use the new plan. Connections accepted before
it keep the plan and generation they began under and are asked to finish, so a
superseded generation drains independently of the one that replaced it. A second
reload is deferred until the previous generation has drained, so only one
superseded generation exists at a time.

A reload changes routes, virtual hosts, budgets and service definitions. Each
plan bank owns its static roots, proxy routes and cache bindings. Connections
accepted before publication retain that complete service generation while they
drain. Only after its final connection closes are its roots, idle upstream
connections and binding slots released for reuse. Repeated reloads therefore
alternate between two bounded banks rather than appending service state.

Process-owned state still requires a restart. That includes feature selection,
TLS policy, secrets, telemetry, cache storage, ACME, administration, the server
name and process-wide connection limits. A reload may change plaintext listener
policy and may rebind a secure listener without changing its name, TLS policy or
protocol set. An unchanged listener set leaves the sockets untouched.

A host names itself with either `server_name` for a single name or `names` for several; declaring both is a conflict, and declaring neither uses the host block's own key as its name. Every name a host declares is a name it answers to, and each is compiled into its own routing pattern, so a host with three names serves all three rather than only the first. A name may be an exact host, a `*.suffix` wildcard, or carry an explicit port.

Precedence between names is by specificity and never by the order they are written: an exact name beats a wildcard suffix, a longer suffix beats a shorter one, and a pattern naming a port beats one that does not. Two hosts that claim the same name for the same path are refused at configuration time rather than one shadowing the other.

Precedence between the paths of one host is by specificity too, so a `/**` route may come first or last. A route's `path` matches that path alone, or with a closing `/**` that path and everything below it: `/api/**` matches `/api`, `/api/` and `/api/users`, and not `/apix`. The longest match wins, and at the same place an exact segment beats a `/**`. Two routes of one host with the same path are refused.

Services support `static`, `proxy`, `application`, `fixed`, `redirect`, and `native` kinds. Secret providers support `env`, `file`, `os`, and `application`. Availability is supplied as a target and build capability set, so unsupported providers and transports are rejected before construction.

Two of those kinds answer without touching a filesystem or an upstream. `fixed` returns one body to every request, and `redirect` returns a location.

```toml
[service.greeting]
kind = "fixed"
body = "hello from hedge\n"
content_type = "text/plain; charset=utf-8"

[service.docs]
kind = "redirect"
target = "https://example.test/docs/"
status = 308
```

A `fixed` service defaults to status 200 and `text/plain; charset=utf-8`. A `redirect` defaults to 302 and accepts 300 through 308, so a permanent redirect states its 301 or 308 explicitly.

### Proxied request bodies

A `proxy` service streams a request's body to the upstream as the client sends
it. At most 8 KiB for each request waits inside the proxy, and an upstream that
reads slowly slows the client down. The upstream is given the body's
`Content-Length` when the client stated its length, and a chunked body when it
did not. A request with a transfer coding other than `chunked` is answered 501.

- A request with a body that an upstream may have looked at is not sent again,
  so a failure is answered 502. It goes to another connection only when no
  upstream has seen it, because none could be reached or an HTTP/2 upstream said
  so, and no more than 8 KiB of its body has been read.
- An upstream may answer before it has the whole body. Its answer is relayed at
  once, and the body goes on being sent behind it, neither waiting for the other.
  A gRPC call where both sides stream works that way.
- An answer that is complete ends the request. What is left of the body is not
  sent. An HTTP/1.1 connection is then not used again, and an HTTP/2 upstream is
  told that the stream is over. An HTTP/1.1 upstream that answers with an error
  and `Connection: close` gets no more of the body either.
- When a client breaks its body off, or sends more than `max_body_bytes`, after the
  answer began, the answer breaks off too.
- A client that stops sending is answered 408 once `request_ms` has passed with no
  more of the body (see [Request timeouts](#request-timeouts)). That does not count
  against the upstream.
- An upstream that stops taking the body, or has all of it and does not answer, is
  given up after half of the time the request has left, and the request is answered
  504.

### Proxied trailers

What a client sends behind a request's body, and an upstream behind an answer's,
is passed on, whichever versions the two speak. gRPC reports the outcome of a call
that way.

- Fields that concern one connection are left out. The client's `TE: trailers`
  reaches the upstream, and so does `Trailer`.
- HTTP/1.1 has a place for trailers only behind a chunked body, and HTTP/1.0 has
  none. Where there is no place the message goes on without them.
- Trailers have the limits of the head they follow: `max_header_bytes` and
  `max_header_count` of `server.limits` behind a request, `max_response_header_bytes`
  and `max_response_header_count` behind an answer. Over HTTP/1.1 the head and the
  trailers of one message share those bytes. Over HTTP/2 and HTTP/3 a message has 32
  trailers of 4 KiB together at most. An answer with more breaks off and is logged with
  `response_trailer_limit`.
- An answer served from the cache has none.

### Upstream connections

A `proxy` service keeps the connections it opens to its upstreams in a pool and
sends each later request to the same upstream over an idle one. Over HTTP/1.1 it
opens as many as there are requests in flight. To keep fewer in flight, name a budget on the
service and set its `concurrency`. When the host has no memory or no open files
left for another, the request is answered `503 Service Unavailable` and the idle
ones are closed. Two settings decide how long a pooled connection is kept:

```toml
[service.api]
kind = "proxy"
upstream = "127.0.0.1:8081, 127.0.0.1:8082"
upstream_idle_ms = 60000
upstream_lifetime_ms = 3600000
```

- `upstream_idle_ms` is how long a connection may wait in the pool between
  exchanges. Once it passes, the pool closes the connection. It defaults to
  60000 (one minute). Set it below the upstream server's own keep-alive
  timeout, so the pool closes an idle connection before the upstream does and
  never sends a request on one the upstream is closing.
- `upstream_lifetime_ms` is the age, counted from when the connection opened,
  after which it is no longer reused. A connection that reaches it finishes
  the exchange it carries and is then closed, and one that reaches it idle is
  closed at once. It is unset by default, so a connection is reused for as long
  as it stays open.

Neither setting ever cuts an exchange short. The time an exchange may take is
bounded by the request's own deadline. Both take positive milliseconds, and
either one on a service that is not a `proxy` is refused. A pooled connection
serves only the service that opened it, so each service's settings govern its
own connections, and a reload that changes them applies to the connections
the new generation opens.

### HTTP/2 upstreams

hedge speaks HTTP/1.1 to an upstream unless the service names HTTP/2, which a gRPC
server needs:

```toml
[service.grpc]
kind = "proxy"
upstream = "127.0.0.1:50051"
upstream_protocol = "h2"
```

- `upstream_protocol` is `"http/1.1"` or `"h2"`, and applies to every upstream of
  the service. HTTP/2 is spoken in cleartext and from the first byte, so the
  upstream has to expect it. One that doesn't fails with `response_invalid`.
- Clients may use any version, whatever the upstream speaks.
- Requests to one upstream share a connection, up to as many at a time as the
  upstream takes and `server.limits.max_concurrent_streams` allows. Past that hedge
  opens another. Each is held to `server.limits.connection_memory_bytes`, and takes
  fewer requests where that is too little for so many.
- A request that fails on its own costs no other. A connection the upstream closes
  or is leaving is replaced, and requests the upstream says it never looked at are
  sent again whatever their method.
- A WebSocket can't be opened through such a service. Its request is passed on as
  an ordinary one, without the upgrade.

### Failing upstreams

An upstream that fails 5 requests in a row gets no more of them for 5 seconds,
while another one of the service can serve them. After that it gets one request
at a time until two have succeeded. A failure is a connection that could not be
opened or broke off, an answer hedge could not read, or none in time. An error
the application answers with, a 500 for instance, is an answer like any other.

A request is never refused because its upstreams have failed before. With a
single upstream, or when all of them are failing, it goes to the one whose last
failure is the longest ago.

Every failure is logged with `code = "upstream_failed"`, the `service`, the
`upstream` and the `reason`. It is a warning with `retried = true` when hedge tries
the request again, and an error when the client is left with a 502, a 503, a 504 or
half an answer. `reused` says whether the connection had served an earlier request,
and `detail` is what the operating system said of it, or the error an HTTP/2 upstream
gave, where either said anything.

| `reason` | What happened |
| --- | --- |
| `connect_failed` | No connection could be opened. `detail` is often `connection refused`: nothing listens there. |
| `connect_timed_out` | None was open in time. |
| `closed_early` | The upstream closed the connection before its answer was whole. Over HTTP/2 it may have ended just this request: `detail` is its error, such as `refused_stream`, or `goaway` when it is leaving and never looked at the request. |
| `connection_broken` | The connection broke off, for instance with `connection reset`. |
| `response_invalid` | Its answer is not in the protocol hedge speaks to it, or can't be passed on. |
| `response_head_limit` | The head of its answer is past a limit, which a `response_head_refused` record names. |
| `response_trailer_limit` | What followed the body of its answer is past a limit, see [Proxied trailers](#proxied-trailers). |
| `response_timed_out` | It had not answered in time, or stopped in the middle of its answer. |
| `upgrade_invalid` | It agreed to a WebSocket with the wrong key. |
| `out_of_resources` | hedge had no memory or no descriptor for it. It isn't held against the upstream. |

### WebSockets

A `proxy` service passes WebSockets on with nothing to configure, over every
protocol its listener speaks. When a client asks to open one, hedge sends the
upstream an HTTP/1.1 request with its upgrade, unless the service speaks HTTP/2
to it. If the upstream agrees, hedge relays the bytes both ways without reading
them. Any other answer reaches the client as an ordinary response.

- Over HTTP/1.1 the WebSocket takes the client's connection over. Over HTTP/2 and
  HTTP/3 it is one stream of it, opened by an extended `CONNECT` (RFC 8441, RFC
  9220), and the connection's other requests go on beside it. It ends its own
  stream and never the connection.
- An HTTP/1.1 request that asks for another protocol, or leaves out a part of the
  handshake, is passed on without its upgrade. An extended `CONNECT` for another
  protocol is answered `501`, as is one to a service that opens no WebSocket.
- For a WebSocket on a stream hedge makes the handshake with the upstream itself. An
  upstream that answers it with a `2xx` instead of agreeing is answered for with
  a `502`, since the client would take that for an open WebSocket.
- `server.timeouts.tunnel_ms` closes a WebSocket on which neither side has sent
  or taken anything for that long, 60 seconds unless it is set. One that is still
  reading a large message goes on, however slowly it reads. An application whose
  WebSockets are quiet for longer sends pings, or raises it. An HTTP/3 connection
  on which nothing at all is sent also ends after `server.timeouts.keep_alive_ms`, 75
  seconds unless it is set, and takes its WebSockets along, so raise both.
- An open WebSocket holds none of a budget's `concurrency`, and the request's
  deadline no longer applies to it.
- A graceful stop lets open WebSockets go on until `server.timeouts.drain_ms`
  has passed and then closes them. A reload does the same to those of the
  configuration it replaces. Clients are expected to reconnect.
- A slow reader on one side slows the other down, and hedge holds at most 8 KiB
  each way for it, besides what the client's window lets it send on an HTTP/2 or HTTP/3
  stream. The other streams of the connection are not slowed.

## Automatic certificate management

```toml
[server.features]
acme = true

[acme]
directory = "https://acme-v02.api.letsencrypt.org/directory"
trust = "/etc/ssl/certs/ca-certificates.crt"
contact = "mailto:ops@example.com"
terms_agreed = true
storage = "/var/lib/hedge/acme"

[acme.certificate.example]
listener = "public"
names = ["example.com", "www.example.com"]
challenge = "http-01"

[service.acme]
kind = "native"
target = "acme-challenge"

[[route]]
name = "acme"
host = "example"
path = "/.well-known/acme-challenge/**"
service = "acme"
```

`[acme]` holds the account: the authority, how it is trusted, the contact,
where state is stored, and `renew_before`. Each `[acme.certificate.<id>]`
table declares one managed certificate with its `names`, `challenge` and
`listener`. A certificate covers as many names as it lists, and the authority
has the last word on how many it accepts: Let's Encrypt takes 100. Each name is
listed once. `storage` has at most 3712 bytes, which leaves room for its files in the longest path the kernel takes.
What an issuance works in is sized by the names it is for, and is given back
once the certificate is issued or the attempt has failed. `names`, `challenge`
and `listener` directly in `[acme]` are refused with a message naming the table. `storage` is a
directory the process owns: it is created with owner-only permissions and every
file in it, including every private key, is written owner-only and replaced
atomically. Every key file hedge reads back from it goes through the same
exposure check as a TLS key file.

`listener` names the TCP listener with the TLS policy that owns the live
credential generation. Hedge copies a verified ACME chain and PKCS#8 key into
that listener before it begins serving, then rotates later renewals in the
same listener-owned two-bank store. Existing connections keep their leased
generation while new handshakes use the replacement.

### Several certificates

Distinct projects on one hedge usually want distinct certificates, so one
project's failed validation cannot hold back another's renewal and a domain
never has to share a certificate with an unrelated one. Each table is one
more certificate:

```toml
[acme.certificate.blog]
listener = "public"
names = ["blog.example", "www.blog.example"]

[acme.certificate.shop]
listener = "public"
challenge = "tls-alpn-01"
names = ["shop.example"]
```

An id is 1 to 255 of `a-z`, `0-9`, `-` and `_`. A
configuration that names the same domain in two certificates is refused at load.

All of them are one ACME account, whose key is `account.key` at the storage
root. Each certificate keeps its record and keys in a directory of its own,
`<storage>/<id>/`.

Each certificate renews on its own schedule, backs off on its own failures,
and is installed into its listener's generation without touching any other.
A listener serves its TLS policy's configured identities beside every managed
certificate installed into it, and a handshake selects among them by SNI. A
managed certificate takes over a configured identity of exactly the same name,
so a placeholder configured for a name is served only until the first
issuance. The TLS policy's `default` still names the identity a client reaches when its server
name matches none of them, whether that identity is configured or has been
taken over.

Each certificate has a health check, `acme.<id>`, that is ready while the
certificate it holds has not expired. The checks are reported in `/state` and
never required for readiness, since one certificate that cannot renew must not
take every other site out of rotation. Failure logs name the certificate by
the same `acme.<id>` component.

With metrics on, every configured certificate is reported under a
`certificate` label naming its id, read from its manager as `/metrics`
streams, so these series take nothing from `metric_series`:

- `hedge_acme_certificate_expiry_seconds{certificate}`: seconds until the held
  certificate expires, measured at the scrape, negative once it has, and 0
  while none is held.
- `hedge_acme_renewals_total{certificate,outcome}`: issuance attempts that
  `succeeded` or `failed`, counting every attempt from discovery to storing the
  certificate.
- `hedge_acme_consecutive_failures{certificate}`: failed attempts since the
  last one that succeeded.
- `hedge_acme_last_issued_timestamp_seconds{certificate}`: the unix time this
  process last obtained the certificate, 0 until it has. A certificate
  recovered from storage at start does not set it.

The counters and the timestamp start over when the process does.

`renew_before` is the lead, in seconds, before expiry at which each certificate
is renewed. It defaults to thirty days, which suits the ninety-day certificates
public authorities issue. One that lives for less is renewed with a third of its life
left, or half where it lives for under ten days, whenever `renew_before` is longer than
that.

`challenge` selects `http-01` (the default), `dns-01`, or `tls-alpn-01`.

`http-01` requires a route to the native `acme-challenge` service, and a
configuration that enables `http-01` without one fails to load rather than
discovering it at the first renewal. The route must be reachable on port 80 for
the names being validated.

`dns-01` needs something that can write a zone. Hedge does not carry provider
integrations, so an embedder supplies a publisher through
`acme.open_with_publisher` and gets everything else unchanged. A TOML-only
deployment that selects it fails to load.

`tls-alpn-01` answers RFC 8737 through the named secure listener. During one
validation Hedge presents a transient certificate only when the client offers
`acme-tls/1` and its SNI exactly matches the authorization name. Each
certificate presents from a slot of its own, so several certificates can
validate through one listener at the same time. Its critical
`acmeIdentifier` extension is accepted only by that explicit challenge path;
ordinary TLS handshakes continue to select the listener's configured
certificate.

`trust` names a PEM anchor bundle used to authenticate every HTTPS URL the
authority publishes. A public deployment normally points it at the operating
system's CA bundle. It is read with mach-tls's `tls.cert.bundle`: text between
blocks is ignored, and a block that cannot become an anchor (malformed, not a
certificate, an algorithm outside this verifier, or a duplicate) is skipped,
since every system bundle carries some. A missing, unreadable or oversized
bundle, or one with no usable anchor at all, fails manager construction rather
than opening an unverified connection.

The authority's name is looked up when a connection to it is opened, and each of
its addresses is tried. Hedge starts and serves without DNS, and an attempt that
finds none is a failed one, which backs off and is made again.

The authority client accepts ECDSA-SHA384 signatures from P-384 issuers. P-384
is a chain-verification algorithm here, not a key-exchange group or a local
client identity. The public staging check covers that WebPKI path, while local
Pebble issuance covers the complete authenticated transport and issuance path.

`origin` is how a local authority is reached: a `host:port` spoken to in
cleartext, for an authority whose URLs still say `https` because the protocol
requires it. It applies to the one configured authority and nothing else, and
cannot be combined with `trust`. Without either setting an `https` directory is
refused rather than silently reached in cleartext or without verification. A
conformance stack that terminates TLS in front of the authority and passes
every ACME byte through unchanged is exactly what `origin` is for.

Renewal is driven from the serving loop. A certificate inside its renewal lead
is renewed with jitter so a fleet does not renew in lockstep; a failure backs
off within a ceiling against a fixed attempt budget; and a clock that moves
backwards replans rather than firing. With `acme` disabled nothing is
allocated, no directory is opened, and the serving loop takes no ACME step.

## Telemetry and administration

```toml
[[listener]]
name = "admin"
address = "127.0.0.1:9090"
protocols = ["http/1.1"]

[secret.admin-token]
provider = "env"
key = "HEDGE_ADMIN_TOKEN"

[telemetry]
logs = true
metrics = true
traces = true
log_stream = "stdout"
log_format = "logfmt"
log_record_bytes = 2048
log_queue_depth = 512
metric_series = 1024
trace_state_bytes = 512

[admin]
enabled = true
listener = "admin"
auth_secret = "admin-token"
max_response_bytes = 8192
```

The log goes to standard output, or to standard error with `log_stream = "stderr"`. Diagnostics hedge prints outside the log always go to standard error: a configuration it refuses, a failure to start, a hosted application's failed step.

A record is one line, as logfmt or, with `log_format = "json"`, as a JSON object. JSON has the keys logfmt has: `timestamp`, `level`, `message` and every field, with numbers and booleans typed and `level` in lowercase (`info`, `error`). Use it where a log platform reads a record's severity from JSON. The `hedge: ready` line and the diagnostics above are plain text in both formats.

Log records use bounded structured fields and an atomic sink contract. Queued sinks must use exactly `log_queue_depth` caller-owned slots, must reject or drop on overload, and must provide a shutdown flush operation. Request progress never accepts a blocking overload policy, so a record that finds the queue full is lost. At 165,000 requests a second, all the test machine could answer, the default of 512 slots lost up to 0.2% of the records, 256 lost 1% to 2% and 1024 lost none. A slot is 8 KiB, and takes memory from the first time a record uses it: about 2 MiB more for every 256 slots. `log_record_bytes` is at most 8192, and at least 15 for logfmt or 19 for JSON. A longer record keeps the leading fields that fit and ends with `truncated` set to true.

`metric_series` is how many series the process holds, which must cover at least the 54 built-in series. A series takes memory when it is registered, about 200 bytes, its name and its labels. With more than one worker the handoff's series, one per worker and one more, are read as `/metrics` streams, so they take nothing from `metric_series` and no memory. Hosted applications register their series from the rest, and one past it is refused (see [Telemetry](HOSTING.md#telemetry)). A series has as many labels, of any length, and as many histogram buckets as its application gives it.

Each background task (see [Background tasks](HOSTING.md#background-tasks)) is reported under a `task` label naming it, read from its report as `/metrics` streams, so these series take nothing from `metric_series`: `hedge_task_runs_total{outcome,task}` (`completed`, `failed`, `abandoned`, the last counting runs cut at the drain deadline), `hedge_task_coalesced_total` (triggers that joined a run already queued), `hedge_task_running` and `hedge_task_queued` (1 or 0), `hedge_task_last_duration_ns` and `hedge_task_max_duration_ns`, `hedge_task_last_success_age_ns` (how long ago the last completed run ended, absent until one has), and `hedge_task_snapshots_published_total` (the sequence of the task's current snapshot).

Trace propagation accepts strict W3C `traceparent` version 00 and bounded `tracestate`. An invalid or oversized `tracestate` is discarded without breaking a valid `traceparent`, as required by the W3C processing model. Trace IDs and span IDs use operating-system entropy. `trace_state_bytes` cannot exceed 512. Export is an application integration and is not configured by Hedge.

The administration listener cannot be referenced by a public virtual host. Authentication runs after listener identity is checked and before endpoint dispatch. The `env` and `file` secret providers resolve in the binary. Embedded deployments may supply `os` and `application` providers through the typed resolver contract. A resolved administration credential may be of any length that a request head has room for and holds no line breaks. It is kept in secret memory and cleared at shutdown.

The administration service exposes `GET /live`, `/ready`, `/metrics`, and `/state`. Liveness reports fatal process health. Readiness additionally requires accepting state, no active drain, and every required health check. `/state` reports liveness, readiness and every registered health check by name, required or not.

`/metrics` is streamed as it is sent, a line at a time, chunked to an HTTP/1.1 client, so it renders every series whatever their number, in a fixed amount of memory per request. `admin.max_response_bytes` bounds the other administration responses, 8192 by default and at most `server.limits.call_memory_bytes`, which they are made in.

## Static files

```toml
[service.site]
kind = "static"
root = "./public"
index = "index.html"
precompressed = true
cache_control = "max-age=600"
cache_control_rules = [
  { path = "/assets/**", value = "public, max-age=31536000, immutable" },
  { path = "/**/*.html", value = "no-cache" },
]
not_found = "/404.html"
media_types = { ps1 = "text/plain; charset=utf-8", webmanifest = "application/manifest+json" }
```

A `static` service serves the files under `root`. `index` names the file a directory request serves, `index.html` by default. With `precompressed` set, a request that accepts `br` or `gzip` is served a `.br` or `.gz` sibling of the file when one exists. Such a file is sent as it is, whether or not the service also compresses its responses ([Compression](#compression)).

`cache_control` is the `Cache-Control` field the service sends, and `cache_control_rules` overrides it for the files whose path matches. The rules are tried in order and the first match wins. A file no rule matches carries `cache_control`, and with neither set the field is not sent. The field goes out on `200`, `206` and `304` responses, for GET and HEAD alike, and never on an error or a redirect.

A rule's `path` begins with `/` and is matched against the path of the file served, relative to `root`. That is the index file for a directory request, so `/` is matched as `/index.html`, and it is the file itself for a precompressed variant. `*` matches within one path segment, `**` matches across segments, and `**/` at the start of a segment also matches no segment, so `/**/*.html` covers `/index.html` as well as `/docs/index.html`. Every other byte matches itself. Each value must be a valid HTTP field value, and both options are refused on any service that is not `static`.

`not_found` names a file under `root`, written as a path that begins with `/`, that is served with status `404` whenever a request finds no file: a missing path, a directory with no index, anything that is not a regular file, a symlink, or a target the path checks refuse. It goes out with its own `Content-Type` and `Content-Length`, and HEAD gets the length with no body. It stands in for a representation that does not exist, so it carries no validators or `Cache-Control` and ignores conditions and ranges. Without `not_found`, or when the file cannot be opened at the time of the request, the `404` has an empty body.

A file's `Content-Type` comes from its extension. The built-in table covers `html`/`htm`, `css`, `js`/`mjs`, `json`, `txt`, `md`, `mach`, `sh` (`application/x-sh`), `xml`, `svg`, `png`, `jpg`/`jpeg`, `gif`, `webp`, `ico`, `woff2`, `woff`, `ttf`, `wasm`, `pdf`, `zip` and `gz`, and anything else goes out as `application/octet-stream` rather than a guess. `media_types` adds or overrides types for this service. Each key is an extension without its dot, matched regardless of case, and each value is the field value sent. A configured type is used before the built-in table, an extension may appear once whatever its case, and `media_types` is refused on any service that is not `static`.

## Compression

```toml
[service.app]
kind = "proxy"
upstream = "127.0.0.1:9000"
compress = true
compress_types = ["text/html", "text/css", "application/json"]
compress_min_bytes = 1024
```

With `compress` set, a service of any kind sends its responses compressed with gzip to clients that accept it. It is off by default, for two reasons:

- **It can leak secrets (BREACH).** An encrypted response still shows its length, and a compressed one gets shorter when the same text occurs in it twice. If a response holds both a secret, such as a CSRF token, and something an attacker can choose, such as a search term it repeats, the attacker can recover the secret by having the victim's browser send many requests and watching the lengths. TLS does not prevent this. Do not compress such responses: leave `compress` off for the service, or have the application send `Cache-Control: no-transform` with them. Static files and responses without secrets are safe to compress.
- **It costs CPU**, on the worker that serves the connection. Files that rarely change are better compressed once and served with `precompressed`.

`compress_types` names the media types to compress, in place of the default ones. Each is a type without parameters and matches that type alone, whatever its case. The default is `text/html`, `text/css`, `text/plain`, `text/javascript`, `text/xml`, `application/javascript`, `application/json`, `application/ld+json`, `application/manifest+json`, `application/problem+json`, `application/xml`, `application/xhtml+xml`, `application/rss+xml`, `application/atom+xml`, `application/wasm` and `image/svg+xml`. Server-sent events need `text/event-stream` in the list.

`compress_min_bytes` is the length below which a response is left alone, 1024 by default. A response that does not say its length is compressed whatever it turns out to be.

A response is also left alone when:

- the client does not accept gzip, or weighs it below `identity` in `Accept-Encoding`
- the client speaks HTTP/1.0, which has no way to tell the end of such a response from a broken connection
- it has a `Content-Encoding` or `Content-Range` already, or a digest of its bytes (`Content-Digest`, `Repr-Digest`, `Digest`, `Content-MD5`)
- it says `Cache-Control: no-transform`
- it has no body, or its status permits none
- there is no memory to spare for it (see [Connection memory](#connection-memory))

A compressed response has `Content-Encoding: gzip` and no `Content-Length`. Its entity tag becomes a weak one, because its bytes are not those the tag was made for. `If-None-Match` works with it as before. `If-Match` and `If-Range` need a strong tag, so a client that only has the compressed form fails the first with `412` and gets the whole response for the second. A compressed response has no `Accept-Ranges`. A range request is answered with a part of the uncompressed form, under its strong tag, so a client never joins parts of the two. Every response that could have been compressed for another client has `Vary: Accept-Encoding`.

What the service has produced is sent as soon as it has nothing more ready, so a response that comes bit by bit, such as server-sent events, reaches the client as it is produced. If the service fails halfway, the client sees the response break off, compressed or not.

With `cache` set too, the cache keeps the uncompressed form and each response is compressed as it is sent.

## Caching

```toml
[cache]
enabled = true
memory_bytes = 8388608
disk_bytes = 268435456
disk_root = "/var/cache/hedge"
max_entry_bytes = 1048576
entries = 256
heuristic_percent = 0

[service.assets]
kind = "static"
root = "./public"
cache = true
```

Caching is off by default and is opted into twice: once for the process with `cache.enabled`, and once for each service with `service.<name>.cache`. A service that does not ask for it is never wrapped, so it does not carry so much as a branch per request. With `cache.enabled` false nothing is constructed at all: no entry table, no body arena, no cache root handle, no worker, and no timer.

`memory_bytes` and `disk_bytes` are exact bounds, not targets. Admission reserves an entry's whole declared length before a byte is written and evicts least-recently-used entries until it fits, so the budget holds at every instant rather than on average. An entry longer than `max_entry_bytes` is refused outright. `entries` bounds the entry count independently of the byte budgets. All three belong to the one cache every worker shares, so none of them changes with the number of workers. An entry that is being sent is not evicted, since that would free nothing until it has been sent.

Memory for bodies is handed out in pieces of 1 KiB, so a body in memory counts as its length rounded up to the next KiB. `memory_bytes` also covers what an entry keeps beside its body, whether that is in memory or on disk: its key, its fields and the values it was selected by, each as long as it is. That is a few hundred bytes for most responses. A cache that is mostly on disk needs `memory_bytes` for it, or it holds fewer entries than `disk_bytes` has room for.

Size `entries` against the authorities clients actually use, not against the number of routes. A cache key includes the scheme and the authority the request carried, so one representation is stored once per name it is reached by. A host declaring three names holds three entries for the same file if clients use all three, and a `*.example.com` host holds one entry per distinct subdomain requested rather than one for the wildcard. `Vary` multiplies again on top of that, once per distinct combination of selecting values. None of this is visible from the route count, and running out of entries evicts rather than fails, so an undersized `entries` shows up as a hit rate that quietly falls instead of an error.

A representation larger than a quarter of the memory budget goes to disk when `disk_bytes` and `disk_root` are set. Cache file names come from an internal counter and never from request data. A graceful shutdown removes every file the store wrote; starting up removes any file a killed process left behind, so the disk bound holds across a crash. Only names the store's own counter could have produced are removed.

Every worker serves from the one cache. With a disk root the process starts one store thread that runs every disk read, write and removal for all of them, so no serving worker waits on the disk. A worker hands a request to it and serves other connections until the answer comes back. A body being read or written takes up to 32 KiB of its worker's connection memory for as long as that lasts, and there may be as many as that allows. When it is short, a request that would be a disk hit goes to the origin as a miss, and a response is served without being stored. A disk hit reads its first piece before the response starts, so a slow or full disk never cuts a response short. Shutdown waits for the queue to drain, giving up once `timeouts.stop_ms` passes with no request completing, and then names every request still outstanding.

`heuristic_percent` is the fraction of a representation's age at its `Last-Modified` that a response with no explicit freshness may be assumed fresh for, capped at one day. It defaults to zero, which means a response that states no freshness of its own is not stored.

A cache key has at most one fill in flight, whichever `Vary` representation it is for. Until a response is stored, every request for it misses and is answered by the origin, and only the first of those is recorded: the rest are served without being stored. An entry being written cannot be evicted, so recording every concurrent miss of one popular key would crowd the store and evict other keys, most of all while a slow disk holds the writes. The cache does not merge those misses into one origin request.

Hedge is a shared cache. `private`, `no-store`, `Vary: *`, an authorized request without an explicit invitation, and a `206 Partial Content` are all refused. A response carrying `Set-Cookie` is refused unless the origin named that field in a qualified `private="set-cookie"` or `no-cache="set-cookie"`, in which case the field is dropped and the rest of the representation is stored. Fields a qualified directive names are never stored, and hop-by-hop fields never cross into an entry.

A stored entry answers a request only when every field named by the response's `Vary` holds the same value it held for the request that produced the entry. A field sent in several lines counts as all of them. A conditional request and a single byte range are both answered out of the store without reaching the service.

## Validation

Validation resolves:

- listener address conflicts
- protocol and TLS compatibility
- certificate coverage and key compatibility
- route precedence and unreachable routes
- filesystem roots and permissions
- upstream addresses and health policies
- cache and buffer budgets
- timeout relationships
- telemetry destinations
- telemetry storage dimensions and administration isolation
- application provider requirements

Unknown fields are errors. Deprecated fields produce actionable diagnostics and follow a published removal policy.

Diagnostics retain severity, stable code, source, field path, and message. The loader reports unknown fields, wrong types, missing values, duplicate names, address conflicts, unresolved references, unreachable routes, unsupported capabilities, include failures, and resource-bound violations in one bounded diagnostic set.

## Reload

Reload parses and validates a complete candidate configuration. It then constructs candidate certificates, route graphs, upstream pools, caches, and listeners, and resolves application services against the registry supplied at startup.

Activation is atomic. If any required component cannot be constructed, the current generation remains active. Diagnostics identify the candidate source and never mutate current state.

The listener owner binds every candidate TCP, UDP, IPv4, IPv6, and local endpoint before activation. It reserves the configured accept depth before readiness. On successful publication it cancels and closes only the replaced listeners. Connections retain the generation under which they were accepted. A failed bind or accept reservation closes the candidate without changing the active generation or its connections.

The generation store publishes only sealed candidates. Parsing, resolution, validation, and caller-supplied resource construction all complete before the pointer exchange. Readers retain a generation through an atomic publication gate. Replaced generations drain until their last retained reference is released. Failed attempts are observable through attempt count, failure count, candidate identity, and structured failure code.

## Secrets

TOML can reference a secret by provider and key. Secret values are not interpolated into the general configuration tree and never appear in rendered diagnostics.

Providers may include restricted files, environment delivery, operating-system stores, and application-defined services. Provider support is explicit per target.

### Secrets for hosted applications

A hosted application borrows only the secrets its own section grants it:

```toml
[secret.db-password]
provider = "file"
key = "/run/secrets/db"

[application.site.secrets]
database = "db-password"
```

`[application.<name>]` is the section of the application registered as `<name>`, and a section for a name the registry does not hold refuses the configuration, at startup or at a reload. Each key of its `secrets` table is the name the application borrows by, printable characters without spaces, and each value names a `[secret]` declaration. Two applications may borrow different secrets under the same name, and neither can borrow the other's.

Every generation resolves the secrets it grants before it is published, into secret-welded memory, and a secret that cannot be resolved refuses the generation.

A declaration may carry `optional = true` (default `false`) for an integration the application can run without:

```toml
[secret.webhook]
provider = "env"
key = "WEBHOOK_SECRET"
optional = true
```

An optional secret whose source is absent leaves its grant empty, and the generation is published. Absent means the variable is unset or empty, the file does not exist, or an `os` or `application` provider answers zero bytes. Borrowing an empty grant answers `BORROW_MISSING`, as a name that was never granted does, so the application decides at each use whether the integration is on. A source that is present but cannot be used still refuses the generation, optional or not: a value over the limit, an empty or unreadable file, or a provider that fails. A reload resolves the grant again, so a secret that appears later reaches the application with the next reload. The administration credential (`admin.auth_secret`) may not name an optional secret, and the configuration is refused if it does. A `file` secret is the file's bytes, read straight into that memory and handed over as they are, a trailing newline included. An `env` secret is the variable's value, and `os` and `application` secrets come from the provider the embedding program registers (see [Secrets](HOSTING.md#secrets)). A value is at most 4096 bytes. A reload resolves every grant again, so a secret rotated at its source reaches hosted code with the next reload, and grants and declarations may change at a reload. The administration credential is the exception: it is resolved once at startup, so a reload that changes its declaration is refused.

### Application settings

A hosted application's section may carry a `settings` table, which hedge hands to the application as it is (see [Settings](HOSTING.md#settings)):

```toml
[application.site.settings]
greeting = "hello"
ratio = 0.5
peers = ["a", "b"]

[application.site.settings.database]
pool = 8
password = "${SECRET:database}"
```

hedge does not interpret the table. It checks that every key can be addressed, as dotted segments that are each printable and hold no space or dot, and flattens it: an array's elements sit under their indices (`peers.0`), a table's members under its key (`database.pool`), and a value may be a string, an integer, a float, a boolean, an array or a table. `${ENV:...}` is not expanded inside it. A string that is exactly `${SECRET:name}` refers to the grant `name` in the same application's `secrets` table, and one that names no grant of that application refuses the configuration. A reload hands the application its new settings with its new generation.
## Lightweight behavior

Disabled sections create no worker, timer, cache, or background task. Default configuration does not enable proxying, caching, ACME, admin networking, templates, or application sessions.
