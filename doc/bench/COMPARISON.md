# hedge, Caddy and nginx

Caddy does the same job as hedge from one static binary, so it is the closest
comparison. nginx is the bar for speed. This is where hedge 0.25.0 stands beside
both, from the run in [`results/2026-12-24-D00.md`](results/2026-12-24-D00.md).

## Speed

The numbers to compare are CPU per request. The load generator runs on the same
cores as the server, so a request rate can be the generator's limit, and the CPU a
server spent cannot. These are geometric means over 1 KiB, 64 KiB and 1 MiB files
at 64 and 256 connections, in microseconds:

| protocol | hedge | Caddy | nginx | hedge to Caddy | hedge to nginx |
| --- | ---: | ---: | ---: | ---: | ---: |
| HTTP/1.1, cleartext | 170 | 132 | 44 | 1.3x | 3.9x |
| HTTP/1.1 over TLS 1.3 | 395 | 264 | 148 | 1.5x | 2.7x |
| HTTP/2 over TLS 1.3 | 593 | 432 | 172 | 1.4x | 3.4x |
| HTTP/3 over QUIC | 589 | 512 | 264 | 1.2x | 2.2x |

The means hide a split by size. At 64 connections:

| protocol | 1 KiB: hedge | Caddy | nginx | 1 MiB: hedge | Caddy | nginx |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| HTTP/1.1, cleartext | 54 | 96 | 22 | 727 | 223 | 140 |
| HTTP/1.1 over TLS 1.3 | 84 | 98 | 29 | 2,844 | 1,093 | 1,197 |
| HTTP/2 over TLS 1.3 | 140 | 151 | 32 | 4,402 | 1,870 | 1,405 |
| HTTP/3 over QUIC | 49 | 155 | 28 | 7,547 | 2,478 | 2,790 |

**Small responses.** hedge costs less than Caddy on every protocol, from slightly
less on HTTP/2 to a third on HTTP/3. nginx costs less than half of hedge except on
HTTP/3.

**Large responses.** hedge costs 2.4 to 3.3 times what Caddy does. Profiles put
most of it in three places:

- Cleartext files are read into memory and written out again. Caddy and nginx
  hand the file to the kernel with `sendfile`.
- AES-GCM takes three passes over each record, to encrypt, combine and
  authenticate. OpenSSL and Go do it in one.
- HTTP/2 fills its TLS records only half, so it seals and writes twice as many. In
  HTTP/3 the work done for each packet is spread over many small steps.

An HTTP/3 connection is also served by one worker, so it moves what one core can.
The HTTP/3 rates of all three servers are floors, as [the README](README.md)
explains.

## Memory

Peaks over the whole matrix, with every listener open, QUIC included:

| server | lowest cell | highest cell |
| --- | ---: | ---: |
| hedge | 53 MiB | 165 MiB |
| Caddy | 50 MiB | 101 MiB |
| nginx | 77 MiB | 458 MiB |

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
and a stack without C, and serves mostly small responses.
