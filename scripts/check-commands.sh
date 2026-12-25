#!/usr/bin/env bash
# What a person sees who mistypes something: one plain sentence and an exit code, from the server and from the lupa command.
# Run scripts/build.sh first.
set -uo pipefail
cd "$(dirname "$0")/.."
OUT=build/commands-check
rm -rf "$OUT" && mkdir -p "$OUT"
export LUPA_CONFIG="$PWD/$OUT/config"
unset LUPA_SERVER LUPA_AGENT_KEY LUPA_APP LUPA_USERS LUPA_SOURCES JAVA_TOOL_OPTIONS
PIDS=
trap 'kill $PIDS 2>/dev/null || true' EXIT
# expect <exit code> <text that has to be there> <command...>: no stack trace, no message of the shell itself
expect() {
  code=$1; text=$2; shift 2
  timeout 10 "$@" > "$OUT/said" 2>&1 < /dev/null; got=$?
  if [ "$got" != "$code" ] || ! grep -qF -- "$text" "$OUT/said" || grep -qE "Exception|^\s+at |can't shift|: not found$|^set -u" "$OUT/said"; then
    echo "FAIL: '$*' ended with $got, expected $code and: $text"; head -5 "$OUT/said"; exit 1
  fi
}
server() { code=$1; text=$2; shift 2; expect "$code" "$text" java -jar build/lupa-server.jar --data "$OUT/data" "$@"; }
expect 0 "--sources" java -jar build/lupa-server.jar --help
expect 0 "lupa server " java -jar build/lupa-server.jar --version
server 2 "--port needs a value" --port
server 2 "unknown option --prot" --prot
server 2 "unknown option --prot" --prot 7400
server 2 "--port needs a number, not 'abc'" --port abc
server 2 "--port has to be from 1 to 65535" --port 99999
server 2 "there is no file /no/such/file" --users-file /no/such/file
server 2 "there is no file /no/such/file" --tls-keystore /no/such/file
server 2 "cannot listen on 1.2.3.4:7488" --bind 1.2.3.4 --port 7488
java -jar build/lupa-server.jar --data "$OUT/data" --port 7489 --agent-key commands_0123456789 --request-days 99 --keep-events -5 --sources /no/such/folder > "$OUT/server.log" 2>&1 &
PIDS=$!
for _ in $(seq 1 40); do curl -s --noproxy '*' -o /dev/null http://127.0.0.1:7489/health && break; sleep 0.25; done
for text in "--request-days has to be from 1 to 14, not 99: 14 is used" "--keep-events has to be 1000 or more, not -5: 1000 is used" "there is no folder /no/such/folder"; do
  grep -qF -- "$text" "$OUT/server.log" || { echo "FAIL: the server does not say: $text"; cat "$OUT/server.log"; exit 1; }
done
server 2 "port 7489 is in use by another program" --port 7489

LUPA=build/lupa-agent/lupa
export NO_PROXY=127.0.0.1 no_proxy=127.0.0.1
expect 0 "lupa run <command>" "$LUPA" --help
expect 2 "--app needs a value" "$LUPA" run --app
expect 2 "--server needs a value" "$LUPA" login --server
expect 2 "--key needs a value" "$LUPA" agent --key
expect 127 "there is no program called 'nosuchcmd'" "$LUPA" run --server http://127.0.0.1:7489 nosuchcmd
expect 1 "does not accept this key" "$LUPA" login --server http://127.0.0.1:7489 --key wrong_0123456789
[ ! -e "$LUPA_CONFIG" ] || { echo "FAIL: a wrong key was saved"; exit 1; }
expect 0 "nothing answers at http://127.0.0.1:1 right now" "$LUPA" login --server http://127.0.0.1:1 --key commands_0123456789
expect 0 "saved to" "$LUPA" login --server http://127.0.0.1:7489 --key commands_0123456789
! grep -q "could not be checked" "$OUT/said" || { echo "FAIL: a right key was not recognised"; exit 1; }
echo "OK: wrong options and commands are answered with one sentence, limits that are changed are said, and login checks the key"
