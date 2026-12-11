# Changelog

All notable changes to Lupa are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).

## [0.27.0] — 2026-12-12

### Added
- **Send a request again.** Open a stored request and send it to a test environment an administrator
  listed for the application; Lupa says whether the answer is the same, diverged, or the failure no
  longer happens. **Check a fix against real failures** does this for every failed request of the last
  days (up to 100). Requests that change data go only to targets with their own test data, and every
  send is audited.
- **Database calls.** The SQL each request ran, with its placeholders (bound values are never read),
  timings, rows changed, and N+1 queries flagged. Works with JDBC drivers and connection pools.
- **Log lines of a request.** The lines the application wrote while it served a failing request.
- **Values at the error, automatically.** After a failure in classes nobody watched, the agent watches
  them itself, so the next failure carries the variables of the method it left.
- **Request bodies, on request.** `lupa.capture.bodies=true` in the Spring Boot starter keeps request
  and response bodies, with sensitive values hidden. Off by default.
- **Slow and picked requests.** Requests over a threshold (default 800 ms) are marked; a picked request
  is kept past its expiry. Per-application limits on requests per minute and storage.
- **`lupa login`.** Save the server and key once per machine in `~/.lupa/config`, readable only by you.
  After that `lupa run java -jar my-app.jar` is enough; the application is named after the current
  folder unless `--app` is given.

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
