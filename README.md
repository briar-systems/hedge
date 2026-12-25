# Hedge

Hedge is a web server written in [Mach](https://github.com/briar-systems/mach). It serves static files, proxies to upstreams and hosts Mach applications over HTTP/1.1, HTTP/2 and HTTP/3 from one static binary. TLS, QUIC and HTTP are all Mach, with no C library underneath.

- static files, a reverse proxy with load balancing, and a cache in memory and on disk
- certificates issued and renewed through ACME
- reloads and shutdowns that let open requests finish
- logs, metrics and health checks
- Mach applications that run inside the server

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

The [demos](demo/README.md) add TLS with HTTP/3, and a reverse proxy.

## Documentation

- [Configuration](doc/CONFIGURATION.md): every option, with its default
- [Hosting applications](doc/HOSTING.md): run Mach code inside hedge
- [Benchmarks](doc/bench/COMPARISON.md): hedge beside Caddy and nginx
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
