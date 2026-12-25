# Hedge

Hedge is a web server written in [Mach](https://github.com/briar-systems/mach). It serves static files, proxies to upstreams and hosts Mach applications over HTTP/1.1, HTTP/2 and HTTP/3, from one static binary of about 3.5 MB. TLS, QUIC and HTTP are all Mach, with no C library underneath.

- **Protocols:** HTTP/1.1, HTTP/2 and HTTP/3, over TLS 1.3 or QUIC, with SNI, session resumption, client certificates and the PROXY protocol
- **Static files:** ranges, conditional requests, precompressed variants and cache rules by path
- **Reverse proxy:** load balancing and pooled connections, over HTTP/1.1 to the upstream
- **Cache:** shared by every worker, in memory and on disk, with exact limits
- **Certificates:** issued and renewed through ACME, and installed without a restart
- **Operations:** reload without dropping connections, graceful shutdown, structured logs, metrics, trace propagation and health checks
- **Applications:** Mach code runs inside the server, with streaming, WebSockets and background tasks
- **Limits:** memory has a fixed budget, and work past it is refused

## Quick start

Download an archive for Linux, macOS or Windows from the [releases](https://github.com/briar-systems/hedge/releases) and unpack it. Save this as `hedge.toml`:

```toml
[server]
name = "example"

[[listener]]
name = "public"
address = "127.0.0.1:8080"
protocols = ["http/1.1", "h2"]

[host.site]
listener = "public"
server_name = "localhost"

[service.files]
kind = "static"
root = "./public"

[[route]]
name = "everything"
host = "site"
path = "/**"
service = "files"
```

Then give it something to serve:

```sh
mkdir public
echo hello > public/index.html
./hedge hedge.toml
```

`curl http://localhost:8080/` answers `hello`. Ctrl-C lets open requests finish and stops the server.

The [demos](demo/README.md) add TLS with HTTP/3, and a reverse proxy. [Configuration](doc/CONFIGURATION.md) covers every option.

## Performance

Requests per second with 256 connections, on an AMD Ryzen 7 5800X3D:

| protocol | file | hedge | Caddy | nginx |
| --- | --- | ---: | ---: | ---: |
| HTTP/1.1 | 1 KiB | 217,095 | 109,149 | 320,042 |
| | 64 KiB | 139,337 | 99,974 | 227,124 |
| | 1 MiB | 22,970 | 27,172 | 26,879 |
| HTTP/1.1 over TLS | 1 KiB | 151,450 | 116,178 | 305,294 |
| | 64 KiB | 48,675 | 50,026 | 64,808 |
| | 1 MiB | 5,258 | 6,420 | 5,846 |
| HTTP/2 over TLS | 1 KiB | 131,456 | 69,483 | 228,807 |
| | 64 KiB | 45,654 | 28,460 | 51,605 |
| | 1 MiB | 3,720 | 3,639 | 3,228 |
| HTTP/3 | 1 KiB | 21,532 | 17,503 | 17,697 |
| | 64 KiB | 4,219 | 6,176 | 3,683 |
| | 1 MiB | 380 | 531 | 537 |

The numbers are from hedge 0.28.0, Caddy 2.11.4 and nginx 1.30.9. The load generator shares the CPU with the server, so they are lower than the servers could reach alone. HTTP/3 is measured with a slower client, so compare its rows only with each other.

hedge is well ahead of Caddy for small files, and nginx is ahead of both. Large files over HTTP/3 are hedge's weakest case. The [comparison](doc/bench/COMPARISON.md) has the CPU and memory each server used, and [the benchmark](doc/bench/README.md) can be run again with one script.

## Status

Hedge is before 1.0, so a minor release can change the configuration or the API. The [changelog](CHANGELOG.md) marks what breaks. Know this before you rely on it:

- TLS 1.2 is not supported, and a client that has nothing newer is refused.
- The proxy does not pass WebSocket upgrades on. Only an application hosted in hedge can accept one.
- ACME is tested against Let's Encrypt's staging directory. No certificate has been issued from the production one yet ([#310](https://github.com/briar-systems/hedge/issues/310)).
- One worker serves each HTTP/3 connection, so a single connection is limited to one CPU core.
- One address may hold 100 connections by default. Behind a load balancer or NAT, raise `server.limits.max_connections_per_peer`.

Every release is tested on Linux and Windows on x86-64, and on macOS on x86-64 and Apple silicon. The Linux builds for arm64 and riscv64 are compiled but not tested there.

## Documentation

| | |
| --- | --- |
| [Configuration](doc/CONFIGURATION.md) | every option, with its default and its limits |
| [Hosting applications](doc/HOSTING.md) | run Mach code inside hedge |
| [Security](doc/SECURITY.md) | what hedge trusts, and how it handles secrets |
| [Architecture](doc/ARCHITECTURE.md) | how the parts fit together |
| [Production requirements](doc/PRODUCTION.md) | what a release has to prove |
| [Validation](doc/VALIDATION.md) | how hedge is tested |
| [Roadmap](doc/ROADMAP.md) | what comes next |

## Building

Building needs mach 8.23.0 or later. The first command fetches the dependencies that `mach.toml` pins into `dep/`.

```sh
mach dep pull .
mach build . -p release
mach test . --all
```

The binary is written below `out/`. The [interoperability](test/interop/README.md), [load](test/load/README.md) and [fuzz](test/fuzz/README.md) suites run locally from `test/`.

## Related projects

Hedge is built from libraries that work without it: [mach-http](https://github.com/briar-systems/mach-http), [mach-tls](https://github.com/briar-systems/mach-tls), [mach-quic](https://github.com/briar-systems/mach-quic), [mach-acme](https://github.com/briar-systems/mach-acme), [mach-crypto](https://github.com/briar-systems/mach-crypto) and [mach-std](https://github.com/briar-systems/mach-std). [Laurel](https://github.com/briar-systems/laurel) is a web framework that runs in hedge through [graft](https://github.com/briar-systems/graft). [Project boundaries](doc/PROJECTS.md) says which one owns what.

## License

[MIT](LICENSE)
