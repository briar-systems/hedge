# hedge, Caddy and nginx

Caddy does the same job as hedge from one static binary, so it is the closest
comparison. nginx is the bar for speed. This is where hedge 0.31.0 stands beside
both, from the run in
[`results/2026-12-25-D00-0.31.0.md`](results/2026-12-25-D00-0.31.0.md).

## Speed

The numbers to compare are CPU per request. The load generator runs on the same
cores as the server, so a request rate can be the generator's limit, and the CPU a
server spent cannot. These are geometric means over 1 KiB, 64 KiB and 1 MiB files
at 64 and 256 connections, in microseconds:

| protocol | hedge | Caddy | nginx | hedge to Caddy | hedge to nginx |
| --- | ---: | ---: | ---: | ---: | ---: |
| HTTP/1.1, cleartext | 86 | 136 | 44 | 0.6x | 2.0x |
| HTTP/1.1 over TLS 1.3 | 223 | 262 | 148 | 0.9x | 1.5x |
| HTTP/2 over TLS 1.3 | 229 | 443 | 175 | 0.5x | 1.3x |
| HTTP/3 over QUIC | 377 | 526 | 270 | 0.7x | 1.4x |

The means hide a split by size. At 64 connections:

| protocol | 1 KiB: hedge | Caddy | nginx | 1 MiB: hedge | Caddy | nginx |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| HTTP/1.1, cleartext | 52 | 100 | 22 | 187 | 228 | 141 |
| HTTP/1.1 over TLS 1.3 | 68 | 98 | 27 | 1,224 | 1,110 | 1,220 |
| HTTP/2 over TLS 1.3 | 74 | 154 | 33 | 1,168 | 1,947 | 1,440 |
| HTTP/3 over QUIC | 41 | 156 | 28 | 3,423 | 2,652 | 2,805 |

**Small responses.** hedge costs less than Caddy on every protocol, from two
thirds of it on HTTP/1.1 over TLS to about a quarter on HTTP/3. nginx costs less
than half of hedge except on HTTP/3.

**Large responses.** hedge costs less than Caddy over cleartext, and less than
both over HTTP/2. Two gaps remain:

- HTTP/1.1 over TLS costs 1.1 times what Caddy does, and the same as nginx.
- HTTP/3 costs 1.3 times what Caddy does, and 1.7 times with 256 connections. The
  work done for each packet is spread over many small steps.

An HTTP/3 connection is also served by one worker, so it moves what one core can.
The HTTP/3 rates of all three servers are floors, as [the README](README.md)
explains.

## Memory

Peaks over the whole matrix, with every listener open, QUIC included:

| server | lowest cell | highest cell |
| --- | ---: | ---: |
| hedge | 77 MiB | 181 MiB |
| Caddy | 47 MiB | 97 MiB |
| nginx | 77 MiB | 439 MiB |

nginx is seventeen processes here, and pages they share are counted once for each,
so its figures are high.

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
