#!/usr/bin/env bash
# Tries the agent for a whole machine: it is started once, reports the programs running there to a
# server that does not look at its own machine, and connects the one picked through the server,
# without restarting it. Run scripts/build.sh first.
set -euo pipefail
cd "$(dirname "$0")/.."
W="${LUPA_WORKSPACE:-$(cd .. && pwd)}"   # folder that holds the sibling Lupa repositories
OUT=$PWD/build/host-check
rm -rf "$OUT" && mkdir -p "$OUT"
TOKEN=admintoken_0123456789
KEY=hostagentkey_0123456789
# --discover off: this server finds nothing by itself, as if the programs ran on another machine
java -jar build/lupa-server.jar --port 7417 --discover off --data "$OUT/data" --agent-key "$KEY" --user admin:$TOKEN \
  --user reader:readertoken_0123456789:orders:read > "$OUT/server.log" 2>&1 &
PIDS="$!"
java -cp build/demo demo.DemoApp > "$OUT/demo.log" 2>&1 &
DEMO=$!
PIDS="$PIDS $DEMO"
trap 'kill $PIDS 2>/dev/null || true' EXIT
sleep 2
build/lupa-agent/lupa agent --server http://127.0.0.1:7417 --key "$KEY" > "$OUT/agent.log" 2>&1 &
PIDS="$PIDS $!"
build/lupa-agent/lupa agent --server http://127.0.0.1:7417 --key wrong-key-0123456789 > "$OUT/agent-wrong.log" 2>&1 &
PIDS="$PIDS $!"
sleep 5
python3 - "$TOKEN" "$DEMO" <<'PY'
import json, sys, time, urllib.request
token, demo = sys.argv[1], int(sys.argv[2])

def call(path, method="GET", body=None, who=None):
    request = urllib.request.Request("http://127.0.0.1:7417" + path, method=method, data=json.dumps(body).encode() if body else None,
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
if status != 200 or found.get("enabled") or found.get("processes"):
    fail("the server was meant to find nothing by itself: " + json.dumps(found)[:300])
hosts = found.get("hosts") or []
if len(hosts) != 1:
    fail("expected the one machine with an agent, got " + json.dumps(hosts)[:300])
host = hosts[0]
mine = [process for process in host["processes"] if process["pid"] == demo]
if not mine or mine[0]["language"] != "java" or mine[0]["connected"] or mine[0]["app"] != "demo":
    fail("the demo was not listed as a Java program waiting to be connected: " + json.dumps(host["processes"])[:400])
if any("lupa" in process["name"].lower() for process in host["processes"]):
    fail("the agent or the server listed itself")
if call("/discover", "POST", {"pid": demo, "app": "orders", "host": host["id"]}, who="readertoken_0123456789")[0] != 403:
    fail("a reader could connect a program")
if call("/discover", "POST", {"pid": 999999, "app": "orders", "host": host["id"]})[0] != 409:
    fail("a process the agent never listed was accepted")
if call("/discover", "POST", {"pid": demo, "app": "orders", "host": "nowhere/nobody"})[0] != 409:
    fail("a machine without an agent was accepted")
status, answer = call("/discover", "POST", {"pid": demo, "app": "orders", "host": host["id"]})
if status != 202:
    fail("the request to connect was not taken: %s %s" % (status, answer))
for _ in range(30):
    time.sleep(0.5)
    apps = {app["app"]: app for app in call("/apps")[1]}
    if "orders" in apps and any(agent["online"] and agent["pid"] == demo for agent in apps["orders"]["agents"]):
        break
else:
    fail("the demo did not connect through the machine's agent")
probe = call("/probes", "POST", {"app": "orders", "kind": "line", "class": "demo.OrderService", "line": 9, "endLine": 19, "maxHits": 20})[1]["id"]
time.sleep(6)
if len(call("/events?app=orders&limit=50&probe=" + probe)[1]) < 5:
    fail("the connected program was not watched")
again = [process for process in call("/discover")[1]["hosts"][0]["processes"] if process["pid"] == demo][0]
if not again["connected"]:
    fail("the connected program is still offered as waiting")
print("OK: the machine's agent listed a running Java program, connected it without a restart when it was picked, and it was watched; "
      "readers, unknown processes and unknown machines are refused")
PY
grep -q "refused the agent key" "$OUT/agent-wrong.log" || { echo "FAIL: an agent with the wrong key was not told so"; exit 1; }
grep -q 'charged ok' "$OUT/demo.log" || { echo "FAIL: the demo did not keep running"; exit 1; }
if grep -q "$KEY" "$OUT/demo.log"; then echo "FAIL: the agent key was printed into the program's output"; exit 1; fi
