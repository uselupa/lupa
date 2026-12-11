#!/usr/bin/env bash
# Tries connecting a running program from the server: a Java program started with nothing at all is
# found, connected with one request, watched, and keeps running as before; and a server that other
# machines can reach does not offer this unless asked. Run scripts/build.sh first.
set -euo pipefail
cd "$(dirname "$0")/.."
W="${LUPA_WORKSPACE:-$(cd .. && pwd)}"   # folder that holds the sibling Lupa repositories
OUT=$PWD/build/connect-check
rm -rf "$OUT" && mkdir -p "$OUT"
TOKEN=admintoken_0123456789
java -jar build/lupa-server.jar --port 7414 --data "$OUT/data" --user admin:$TOKEN --user reader:readertoken_0123456789:orders:read > "$OUT/server.log" 2>&1 &
PIDS="$!"
java -jar build/lupa-server.jar --port 7415 --bind 0.0.0.0 --data "$OUT/data-open" --user admin:$TOKEN > "$OUT/open.log" 2>&1 &
PIDS="$PIDS $!"
java -cp build/demo demo.DemoApp > "$OUT/demo.log" 2>&1 &
DEMO=$!
PIDS="$PIDS $DEMO"
trap 'kill $PIDS 2>/dev/null || true' EXIT
sleep 2.5
python3 - "$TOKEN" "$DEMO" <<'PY'
import json, sys, time, urllib.request
token, demo = sys.argv[1], int(sys.argv[2])

def call(path, method="GET", body=None, port=7414, who=None):
    request = urllib.request.Request("http://127.0.0.1:%d%s" % (port, path), method=method, data=json.dumps(body).encode() if body else None,
                                     headers={"Authorization": "Bearer " + (who or token)})
    try:
        with urllib.request.urlopen(request) as answer:
            return answer.status, json.loads(answer.read().decode() or "null")
    except urllib.error.HTTPError as refused:
        return refused.code, json.loads(refused.read().decode() or "null")

def fail(why):
    print("FAIL: " + why)
    sys.exit(1)

status, found = call("/discover")
mine = [process for process in found["processes"] if process["pid"] == demo]
if status != 200 or not found["available"] or not mine or mine[0]["name"] != "DemoApp" or mine[0]["connected"]:
    fail("the running demo was not found: " + json.dumps(found)[:400])
if call("/discover", who="readertoken_0123456789")[0] != 403:
    fail("someone who may only read could list the programs on the machine")
if call("/discover", "POST", {"pid": demo, "app": "orders"}, who="readertoken_0123456789")[0] != 403:
    fail("someone who may only read could connect a program")
if call("/discover", "POST", {"pid": 1, "app": "orders"})[0] != 404 or call("/discover", "POST", {"pid": demo, "app": "not a name!"})[0] != 400:
    fail("a process that was not offered, or a bad name, was accepted")
status, answer = call("/discover", "POST", {"pid": demo, "app": "orders"})
if status != 201:
    fail("connecting the demo was refused: " + json.dumps(answer))
time.sleep(4)
apps = call("/apps")[1]
if not any(app["app"] == "orders" and any(agent["online"] and agent["pid"] == demo for agent in app["agents"]) for app in apps):
    fail("the connected demo does not show as an instance: " + json.dumps(apps))
if not [process for process in call("/discover")[1]["processes"] if process["pid"] == demo][0]["connected"]:
    fail("the demo is still offered for connecting")
if call("/discover", "POST", {"pid": demo, "app": "orders"})[0] != 404:
    fail("a program could be connected twice")
watch = call("/probes", "POST", {"app": "orders", "kind": "line", "class": "demo.OrderService", "line": 9, "endLine": 19, "maxHits": 30})[1]["id"]
time.sleep(5)
events = call("/events?app=orders&limit=50&probe=" + watch)[1]
if len(events) < 5 or "order=Order{" not in events[0]["text"]:
    fail("the connected program was not watched: " + json.dumps(events)[:300])
# connected under the wrong name: disconnect it, and connect the same running program again under another
instance = [agent["agent"] for app in call("/apps")[1] if app["app"] == "orders" for agent in app["agents"]][0]
if call("/discover", "POST", {"disconnect": instance}, who="readertoken_0123456789")[0] != 403:
    fail("someone who may only read could disconnect an instance")
if call("/discover", "POST", {"disconnect": instance})[0] != 200:
    fail("the instance could not be disconnected")
time.sleep(5)
if any(agent["online"] for app in call("/apps")[1] for agent in app["agents"]):
    fail("a disconnected instance is still listed as running")
before = len(call("/events?app=orders&limit=1000")[1])
time.sleep(3)
if len(call("/events?app=orders&limit=1000")[1]) != before:
    fail("a disconnected instance kept sending captures")
if call("/discover", "POST", {"pid": demo, "app": "shop"})[0] != 201:
    fail("a disconnected program could not be connected again")
time.sleep(5)
if not any(app["app"] == "shop" and any(agent["online"] for agent in app["agents"]) for app in call("/apps")[1]):
    fail("the program did not come back under its new name")
again = call("/probes", "POST", {"app": "shop", "kind": "line", "class": "demo.OrderService", "line": 9, "endLine": 19, "maxHits": 30})[1]["id"]
time.sleep(5)
if len(call("/events?app=shop&limit=50&probe=" + again)[1]) < 5:
    fail("the program connected again was not watched")
status, closed = call("/discover", port=7415)
if closed["enabled"] or closed["processes"] or call("/discover", "POST", {"pid": demo, "app": "x"}, port=7415)[0] == 201:
    fail("a server that other machines can reach offered to connect programs without being asked to")
print("OK: a running Java program was found, connected without a restart, watched, disconnected and connected again under another name; readers and a server open to other machines cannot do this")
PY
before=$(grep -c 'charged ok' "$OUT/demo.log"); sleep 2; after=$(grep -c 'charged ok' "$OUT/demo.log")
[ "$after" -gt "$before" ] || { echo "FAIL: the demo stopped working after it was connected"; exit 1; }
grep -q '^\[lupa\] .*:[0-9]*  ' "$OUT/demo.log" && { echo "FAIL: captures were written into the program's own output"; exit 1; } || true
