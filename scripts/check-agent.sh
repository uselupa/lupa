#!/usr/bin/env bash
# Tries the one agent for every language: the same launcher in front of a Java program, a Python
# program and a script that starts both; and that a program still starts when Lupa cannot.
# Run scripts/build.sh first. The Python parts need python3 3.12 or newer and are skipped without it.
set -euo pipefail
cd "$(dirname "$0")/.."
W="${LUPA_WORKSPACE:-$(cd .. && pwd)}"   # folder that holds the sibling Lupa repositories
OUT=$PWD/build/agent-check
rm -rf "$OUT" && mkdir -p "$OUT"
cp -r build/lupa-agent "$OUT/lupa-agent"
KEY=oneagentkey_0123456789
TOKEN=admintoken_0123456789
java -jar build/lupa-server.jar --port 7416 --data "$OUT/data" --agent-key "$KEY" --user admin:$TOKEN > "$OUT/server.log" 2>&1 &
PIDS="$!"
trap 'kill $PIDS 2>/dev/null || true; pkill -f "agent-check-marker" 2>/dev/null || true' EXIT
sleep 1.5
LUPA="$OUT/lupa-agent/lupa run --server http://127.0.0.1:7416 --key $KEY"
PYTHON_OK=0
python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3, 12) else 1)' 2>/dev/null && PYTHON_OK=1
$LUPA --app java-app -- java -Dagent-check-marker=1 -cp build/demo demo.DemoApp > "$OUT/java.log" 2>&1 &
PIDS="$PIDS $!"
if [ "$PYTHON_OK" = 1 ]; then
  (cd $W/lupa-examples/python-demo && exec $LUPA --app python-app -- python3 app.py 0.2 agent-check-marker) > "$OUT/python.log" 2>&1 &
  PIDS="$PIDS $!"
  printf '%s\n' '#!/bin/sh' \
    "java -Dagent-check-marker=1 -cp $PWD/build/demo demo.DemoApp > /dev/null 2>&1 &" \
    "cd $W/lupa-examples/python-demo && exec python3 app.py 0.2 agent-check-marker > /dev/null 2>&1" > "$OUT/both.sh"
  chmod +x "$OUT/both.sh"
  $LUPA --app mixed -- "$OUT/both.sh" > "$OUT/both.log" 2>&1 &
  PIDS="$PIDS $!"
fi
sleep 8
[ "$("$OUT/lupa-agent/lupa" run -- echo started-anyway 2>/dev/null)" = "started-anyway" ] \
  || { echo "FAIL: without a server address the program was not started"; exit 1; }
[ "$(LUPA_SERVER=http://127.0.0.1:7416 "$OUT/lupa-agent/lupa" run --app 'bad name' -- echo started-anyway 2>/dev/null)" = "started-anyway" ] \
  || { echo "FAIL: with a bad setting the program was not started"; exit 1; }
if "$OUT/lupa-agent/lupa" run --server http://127.0.0.1:7416 --app x 2>/dev/null; then echo "FAIL: running nothing was accepted"; exit 1; fi
python3 - "$TOKEN" "$PYTHON_OK" <<'PY'
import json, sys, time, urllib.request
token, python_ok = sys.argv[1], sys.argv[2] == "1"

def call(path, method="GET", body=None):
    request = urllib.request.Request("http://127.0.0.1:7416" + path, method=method, data=json.dumps(body).encode() if body else None,
                                     headers={"Authorization": "Bearer " + token})
    with urllib.request.urlopen(request) as answer:
        return json.loads(answer.read().decode() or "null")

def fail(why):
    print("FAIL: " + why)
    sys.exit(1)

online = {app["app"]: sum(1 for agent in app["agents"] if agent["online"]) for app in call("/apps")}
expected = {"java-app": 1, "python-app": 1, "mixed": 2} if python_ok else {"java-app": 1}
if online != expected:
    fail("instances online " + json.dumps(online) + ", expected " + json.dumps(expected))

def watch(app, cls, first, last):
    return app, call("/probes", "POST", {"app": app, "kind": "line", "class": cls, "line": first, "endLine": last, "maxHits": 30})["id"]

watches = [watch("java-app", "demo.OrderService", 9, 19)]
if python_ok:
    watches += [watch("python-app", "shop.orders", 20, 28), watch("mixed", "demo.OrderService", 9, 19), watch("mixed", "shop.orders", 20, 28)]
time.sleep(7)
for app, probe in watches:
    if len(call("/events?app=" + app + "&limit=50&probe=" + probe)) < 5:
        fail("nothing was captured for " + app + " (" + probe + ")")
print("OK: one launcher connected a Java program" + (", a Python program and a script that starts both" if python_ok else " (Python parts skipped)")
      + "; each was watched; a program still starts when Lupa cannot")
PY
grep -q 'charged ok' "$OUT/java.log" || { echo "FAIL: the Java demo did not run"; exit 1; }
if grep -q "$KEY" "$OUT/java.log"; then echo "FAIL: the agent key was printed into the program's output"; exit 1; fi
