# Changelog

All notable changes to Lupa are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added
- **`lupa login`.** Save the server address and key once per machine, in `~/.lupa/config`, readable
  only by you (`lupa logout` forgets them). After that, `lupa run` and `lupa agent` need no options.
- **The application is named after the current folder** when `--app` is not given, so
  `lupa run java -jar my-app.jar` is all it takes.

### Changed
- `lupa run` takes the command straight after `run`; `--` is still accepted.

## [0.26.1] — 2026-12-12

### Added
- **Requests.** The Java agent records every request a servlet application serves (Spring Boot,
  Tomcat, Jetty; javax and jakarta): method, address, status, time, a few headers and, for a failed
  request, the exception and stack. A new Requests screen in the server shows them.
- Server options `--request-days` (1–14, default 5) and `--keep-requests` (default 50000); an
  administrator can change the retention on the Requests screen.
- Agent option `lupa.requests.max-per-minute` (default 1200).
- `spring-web-demo` example and the `check-requests.sh` end-to-end check.

### Security
- Values of query parameters with a sensitive name are replaced by `***`; headers that carry
  credentials (authorization, cookies, tokens, keys, sessions) are never stored; request and
  response bodies are not stored. Reading requests is written to the history.

### Changed
- The project is split into separate repositories under [uselupa](https://github.com/uselupa);
  all of them carry version 0.26.1.

### Known limits
- Requests are recorded for servlet applications only (not Netty, Vert.x or Python yet).

[0.26.1]: https://github.com/uselupa/lupa/releases/tag/v0.26.1
