# hedge, Caddy and nginx

Caddy does the same job as hedge from one static binary, so it is the closest
comparison. nginx is the bar for speed. This is where hedge 0.28.0 stands beside
both, from the run in
[`results/2026-12-24-D00-0.28.0.md`](results/2026-12-24-D00-0.28.0.md).

## Speed

The numbers to compare are CPU per request. The load generator runs on the same
cores as the server, so a request rate can be the generator's limit, and the CPU a
server spent cannot. These are geometric means over 1 KiB, 64 KiB and 1 MiB files
at 64 and 256 connections, in microseconds:

| protocol | hedge | Caddy | nginx | hedge to Caddy | hedge to nginx |
| --- | ---: | ---: | ---: | ---: | ---: |
| HTTP/1.1, cleartext | 87 | 132 | 44 | 0.7x | 2.0x |
| HTTP/1.1 over TLS 1.3 | 270 | 255 | 146 | 1.1x | 1.8x |
| HTTP/2 over TLS 1.3 | 268 | 438 | 176 | 0.6x | 1.5x |
| HTTP/3 over QUIC | 385 | 508 | 258 | 0.8x | 1.5x |

The means hide a split by size. At 64 connections:

| protocol | 1 KiB: hedge | Caddy | nginx | 1 MiB: hedge | Caddy | nginx |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| HTTP/1.1, cleartext | 54 | 96 | 21 | 190 | 225 | 141 |
| HTTP/1.1 over TLS 1.3 | 82 | 95 | 27 | 1,512 | 1,100 | 1,200 |
| HTTP/2 over TLS 1.3 | 86 | 151 | 32 | 1,358 | 1,926 | 1,481 |
| HTTP/3 over QUIC | 42 | 153 | 26 | 3,586 | 2,584 | 2,357 |

**Small responses.** hedge costs less than Caddy on every protocol, from slightly
less on HTTP/1.1 over TLS to about a quarter on HTTP/3. nginx costs less than half of hedge
except on HTTP/3.

**Large responses.** hedge costs less than Caddy over cleartext, and less than
both over HTTP/2. Two gaps remain:

- HTTP/1.1 over TLS costs 1.4 times what Caddy does.
- HTTP/3 costs 1.4 times what Caddy does, and 1.7 times with 256 connections. The work done for each packet is spread
  over many small steps.

An HTTP/3 connection is also served by one worker, so it moves what one core can.
The HTTP/3 rates of all three servers are floors, as [the README](README.md)
explains.

## Memory

Peaks over the whole matrix, with every listener open, QUIC included:

| server | lowest cell | highest cell |
| --- | ---: | ---: |
| hedge | 85 MiB | 179 MiB |
| Caddy | 53 MiB | 109 MiB |
| nginx | 78 MiB | 414 MiB |

nginx is seventeen processes here, and pages they share are counted once for each,
so its figures are high. hedge's bounds are declared: connections, requests and
caches have maxima in the configuration, and work past them is refused.

## Configuration

Caddy is much shorter for the common case. A public static site with automatic
certificates and all three protocols is this:

```
example.com {
	root * /srv/www
	file_server
}
```

hedge asks for the same decisions one at a time: a TCP and a QUIC listener, a TLS
policy, an `[acme]` account with its directory and storage, a host for each
listener, a service and a route. In return it checks them before anything binds.
Unknown fields, unreachable routes, two hosts claiming one name, and certificates
that don't cover a name all fail at load. nginx sits between the two, and leaves
certificates to another program.

One default matters behind a proxy or NAT. hedge admits 100 connections from one
peer address, and Caddy and nginx set no such limit. When every client arrives
from one address, raise `server.limits.max_connections_per_peer`. This benchmark
sets it to 1024.

## Certificates

Caddy issues and renews certificates for any name that resolves to it, with no
configuration, and has done so for years. hedge issues and renews through
`http-01`, `dns-01` and `tls-alpn-01`, and installs a renewed certificate without a
restart. No certificate has been issued from Let's Encrypt's production directory
yet, and there are no built-in DNS provider integrations.

## What only hedge has

hedge has no C runtime and no C protocol dependency. TLS, QUIC, HTTP and the
certificate handling are all Mach.

## Which to use

Use nginx when throughput for each core decides it, and Caddy when a site should
work with the least configuration. Both have years of production use that hedge
doesn't. hedge suits a deployment that wants bounded memory, checked configuration
and a stack without C.
