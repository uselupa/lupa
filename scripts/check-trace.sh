#!/usr/bin/env bash
# Tries "trace the next request like this": the call tree of one request, then the lines of one method with their variables,
# and that the classes are put back afterwards. Needs the demo built (see check-requests.sh).
set -euo pipefail
cd "$(dirname "$0")/.."
W="${LUPA_WORKSPACE:-$(cd .. && pwd)}"   # folder that holds the sibling Lupa repositories
JAR="$W/lupa-examples/spring-web-demo/target/spring-web-demo-0.1.0.jar"
[ -f "$JAR" ] || { echo "SKIP: build $W/lupa-examples/spring-web-demo first (mvn -B -q -DskipTests package)"; exit 0; }
KEY=tracecheck_0123456789
ADMIN="Authorization: Bearer admintoken_0123456789"
OUT=build/trace-check
rm -rf "$OUT" && mkdir -p "$OUT"
java -jar build/lupa-server.jar --port 7474 --data "$OUT/data" --agent-key "$KEY" --user admin:admintoken_0123456789 --user reader:readertoken_0123456789:webdemo:read > "$OUT/server.log" 2>&1 &
PIDS="$!"
trap 'kill $PIDS 2>/dev/null || true' EXIT
sleep 1.5
java -javaagent:build/lupa-agent.jar=server=http://127.0.0.1:7474,key=$KEY,app=webdemo,stderr=off -jar "$JAR" --server.port=8088 > "$OUT/app.log" 2>&1 &
PIDS="$PIDS $!"
for i in $(seq 1 40); do curl -s --noproxy '*' -o /dev/null http://127.0.0.1:8088/orders/1 && break; sleep 0.5; done
sleep 4
get() { curl -s --noproxy '*' -o /dev/null "$@"; }
api() { curl -s --noproxy '*' -H "$ADMIN" "$@"; }
state() { api "http://127.0.0.1:7474/requests/trace?app=webdemo"; }
field() { printf '%s' "$1" | grep -o "\"$2\":\"[^\"]*\"" | head -1 | cut -d'"' -f4; }
# a person who may only read cannot start a trace
[ "$(curl -s --noproxy '*' -o /dev/null -w '%{http_code}' -X POST -H "Authorization: Bearer readertoken_0123456789" -d '{"app":"webdemo","endpoint":"GET /orders/{id}/items"}' http://127.0.0.1:7474/requests/trace)" = "403" ] || { echo "FAIL: a reader could start a trace"; exit 1; }
# a bad endpoint is refused
[ "$(curl -s --noproxy '*' -o /dev/null -w '%{http_code}' -X POST -H "$ADMIN" -d '{"app":"webdemo","endpoint":"orders"}' http://127.0.0.1:7474/requests/trace)" = "400" ] || { echo "FAIL: a bad endpoint was accepted"; exit 1; }
# 1. the call tree
api -X POST -d '{"app":"webdemo","endpoint":"GET /orders/{id}/items","mode":"tree"}' http://127.0.0.1:7474/requests/trace > /dev/null
sleep 6 # the agent hears of it and changes the classes
get "http://127.0.0.1:8088/orders/3"; sleep 1 # another endpoint: not the one asked for
[ "$(field "$(state)" state)" = "waiting" ] || { echo "FAIL: another endpoint used up the trace: $(state)"; exit 1; }
get "http://127.0.0.1:8088/orders/7/items"; sleep 6
S=$(state); [ "$(field "$S" state)" = "captured" ] || { echo "FAIL: the trace was not captured: $S"; exit 1; }
RID=$(field "$S" requestId)
T=$(api "http://127.0.0.1:7474/requests/$RID")
printf '%s' "$T" | grep -q '"trace":{"id":"' || { echo "FAIL: the request has no trace: $T"; exit 1; }
printf '%s' "$T" | grep -q '"mode":"tree"' || { echo "FAIL: not a tree"; exit 1; }
printf '%s' "$T" | grep -q 'webdemo.WebDemo","items",' || { echo "FAIL: the method of the endpoint is not in the tree: $T"; exit 1; }
LINES=$(printf '%s' "$T" | grep -o '\[0,"webdemo.WebDemo","items",[0-9]*,[0-9]*' | head -1)
[ -n "$LINES" ] || { echo "FAIL: the top method has no depth 0 and no lines: $T"; exit 1; }
FROM=$(printf '%s' "$LINES" | cut -d, -f4); TO=$(printf '%s' "$LINES" | cut -d, -f5)
# the classes are put back and the next request is not traced
sleep 3; get "http://127.0.0.1:8088/orders/7/items"; sleep 6
LATER=$(api "http://127.0.0.1:7474/requests?app=webdemo&limit=1" | grep -o '"id":"[^"]*"' | head -1 | cut -d'"' -f4)
api "http://127.0.0.1:7474/requests/$LATER" | grep -q '"trace"' && { echo "FAIL: a later request was traced"; exit 1; }
# 2. the lines of one method, with variables
api -X POST -d "{\"app\":\"webdemo\",\"endpoint\":\"GET /orders/{id}/items\",\"mode\":\"lines\",\"class\":\"webdemo.WebDemo\",\"method\":\"items\",\"from\":$FROM,\"to\":$TO}" http://127.0.0.1:7474/requests/trace > /dev/null
sleep 6
get "http://127.0.0.1:8088/orders/7/items"; sleep 6
S=$(state); [ "$(field "$S" state)" = "captured" ] || { echo "FAIL: the lines were not captured: $S"; exit 1; }
L=$(api "http://127.0.0.1:7474/requests/$(field "$S" requestId)")
printf '%s' "$L" | grep -q '"mode":"lines"' || { echo "FAIL: not a lines trace: $L"; exit 1; }
printf '%s' "$L" | grep -q '\["id","7"\]' || { echo "FAIL: the variable id with its value is missing: $L"; exit 1; }
[ "$(printf '%s' "$L" | grep -o '"webdemo.WebDemo",[0-9]*,\[' | wc -l)" -ge 3 ] || { echo "FAIL: fewer than three lines were recorded: $L"; exit 1; }
# the lines are not reported as a watch, and the next request is not recorded line by line
api "http://127.0.0.1:7474/probes" | grep -q 'trace-' && { echo "FAIL: the trace showed up as a watch on the server"; exit 1; }
sleep 3; get "http://127.0.0.1:8088/orders/7/items"; sleep 6
LATER=$(api "http://127.0.0.1:7474/requests?app=webdemo&limit=1" | grep -o '"id":"[^"]*"' | head -1 | cut -d'"' -f4)
api "http://127.0.0.1:7474/requests/$LATER" | grep -q '"trace"' && { echo "FAIL: a later request carried lines"; exit 1; }
echo "OK: a trace waits for the endpoint asked for, records the call tree and then the lines with their variables of one request, readers cannot start one, and the next request is not traced"
