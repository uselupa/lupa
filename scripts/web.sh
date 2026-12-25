#!/usr/bin/env bash
# Builds the web screen (lupa-web) and puts it into lupa-server, which hands it out. Needs Node 22 or newer.
# With --check nothing is changed: it fails when the copy in lupa-server is not the one lupa-web builds now.
set -euo pipefail
cd "$(dirname "$0")/.."
W="${LUPA_WORKSPACE:-$(cd .. && pwd)}"   # folder that holds the sibling Lupa repositories
TO="$W/lupa-server/src/main/resources/dev/lupa/server/web"
[ -d "$W/lupa-web/node_modules" ] || (cd "$W/lupa-web" && npm ci --no-audit --no-fund)
(cd "$W/lupa-web" && npm run build)
FROM="$W/lupa-web/apps/web/dist"
[ -f "$FROM/index.html" ] || { echo "FAILED: lupa-web built no screen" >&2; exit 1; }
if diff -rq "$FROM" "$TO"; then echo "the web screen in lupa-server is the one of lupa-web"; exit 0; fi
if [ "${1:-}" = "--check" ]; then echo "FAIL: lupa-server holds another web screen than lupa-web builds; run lupa/scripts/web.sh and commit lupa-server" >&2; exit 1; fi
rm -rf "$TO" && mkdir -p "$TO" && cp -r "$FROM/." "$TO/"
echo "put the web screen of lupa-web into lupa-server"
