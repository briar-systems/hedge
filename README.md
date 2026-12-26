# Hedge

Hedge is a general-purpose web server, in the same role as nginx or Caddy. It serves files from disk, proxies to applications written in any language, and terminates TLS, over HTTP/1.1, HTTP/2 and HTTP/3. It is a single binary with one configuration file.

- static files, with precompressed variants, byte ranges, cache rules and custom 404 pages
- a reverse proxy with connection pooling, load balancing, WebSockets and gRPC
- virtual hosts, path routing and redirects
- TLS certificates from files, or issued and renewed through ACME
- a response cache in memory and on disk
- gzip compression of responses as they are sent, for the services that ask for it
- configuration reloads and shutdowns that let open requests finish
- structured logs, metrics and health checks

Hedge is written in [Mach](https://github.com/briar-systems/mach), down to TLS, QUIC and HTTP, with no C library for any of them. You don't need Mach to run it, but an application written in Mach can be [built into the server](doc/HOSTING.md) instead of running behind it.

## Quick start

Download a [release](https://github.com/briar-systems/hedge/releases) and unpack it. Save this as `hedge.toml`:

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

To put an application behind the same server, turn the proxy on and add a service and a route for it. The most specific path wins, so everything else still comes from `public`:

```toml
[server.features]
proxy = true

[service.api]
kind = "proxy"
upstream = "127.0.0.1:3000"

[[route]]
name = "api"
host = "site"
path = "/api/**"
service = "api"
```

The [demos](demo/README.md) are ready to run, and include TLS with HTTP/3.

## Performance

CPU time per request in microseconds, as the geometric mean over files from 1 KiB to 1 MiB. Lower is better.

| protocol | hedge | Caddy | nginx |
| --- | ---: | ---: | ---: |
| HTTP/1.1 | 86 | 136 | 44 |
| HTTP/1.1 over TLS | 223 | 262 | 148 |
| HTTP/2 | 229 | 443 | 175 |
| HTTP/3 | 377 | 526 | 270 |

Measured with hedge 0.31.0, Caddy 2.11.4 and nginx 1.30.9 on one machine. The [comparison](doc/bench/COMPARISON.md) splits this by file size, where Caddy does better on some large files, and covers memory and configuration too.

## Documentation

- [Configuration](doc/CONFIGURATION.md): every option, with its default
- [Comparison](doc/bench/COMPARISON.md): hedge beside Caddy and nginx
- [Hosting applications](doc/HOSTING.md): build a Mach application into hedge
- [Security](doc/SECURITY.md): what hedge trusts, and how it handles secrets
- [Architecture](doc/ARCHITECTURE.md): how the parts fit together
- [Changelog](CHANGELOG.md): what each release changes. Before 1.0, a minor release can break a configuration

## Building

```sh
mach dep pull .
mach build . -p release
mach test . --all
```

## Related projects

Hedge is built from libraries that work without it, such as [mach-http](https://github.com/briar-systems/mach-http), [mach-tls](https://github.com/briar-systems/mach-tls), [mach-quic](https://github.com/briar-systems/mach-quic) and [mach-fetch](https://github.com/briar-systems/mach-fetch). [Laurel](https://github.com/briar-systems/laurel) is a web framework that runs in it through [graft](https://github.com/briar-systems/graft). [Project boundaries](doc/PROJECTS.md) says which one owns what.

## License

[MIT](LICENSE)
