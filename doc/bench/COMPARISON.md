# hedge, Caddy and nginx

Caddy does the same job as hedge from one static binary, so it is the closest
comparison. nginx is the bar for speed. This is where hedge 0.27.0 stands beside
both, from the run in
[`results/2026-12-24-D00-0.27.0.md`](results/2026-12-24-D00-0.27.0.md).

## Speed

The numbers to compare are CPU per request. The load generator runs on the same
cores as the server, so a request rate can be the generator's limit, and the CPU a
server spent cannot. These are geometric means over 1 KiB, 64 KiB and 1 MiB files
at 64 and 256 connections, in microseconds:

| protocol | hedge | Caddy | nginx | hedge to Caddy | hedge to nginx |
| --- | ---: | ---: | ---: | ---: | ---: |
| HTTP/1.1, cleartext | 89 | 131 | 44 | 0.7x | 2.0x |
| HTTP/1.1 over TLS 1.3 | 271 | 254 | 145 | 1.1x | 1.9x |
| HTTP/2 over TLS 1.3 | 266 | 431 | 173 | 0.6x | 1.5x |
| HTTP/3 over QUIC | 548 | 491 | 258 | 1.1x | 2.1x |

The means hide a split by size. At 64 connections:

| protocol | 1 KiB: hedge | Caddy | nginx | 1 MiB: hedge | Caddy | nginx |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| HTTP/1.1, cleartext | 55 | 96 | 21 | 193 | 222 | 140 |
| HTTP/1.1 over TLS 1.3 | 83 | 94 | 27 | 1,468 | 1,099 | 1,202 |
| HTTP/2 over TLS 1.3 | 87 | 150 | 32 | 1,313 | 1,906 | 1,384 |
| HTTP/3 over QUIC | 46 | 144 | 26 | 5,853 | 2,690 | 2,812 |

**Small responses.** hedge costs less than Caddy on every protocol, from slightly
less on HTTP/1.1 over TLS to a third on HTTP/3. nginx costs less than half of hedge
except on HTTP/3.

**Large responses.** hedge costs less than Caddy over cleartext and HTTP/2, and is
near nginx on HTTP/2. Two gaps remain:

- HTTP/1.1 over TLS costs 1.3 times what Caddy does.
- HTTP/3 costs 2.2 times what Caddy does. The work done for each packet is spread
  over many small steps.

An HTTP/3 connection is also served by one worker, so it moves what one core can.
The HTTP/3 rates of all three servers are floors, as [the README](README.md)
explains.

## Memory

Peaks over the whole matrix, with every listener open, QUIC included:

| server | lowest cell | highest cell |
| --- | ---: | ---: |
| hedge | 85 MiB | 165 MiB |
| Caddy | 67 MiB | 119 MiB |
| nginx | 77 MiB | 459 MiB |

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
