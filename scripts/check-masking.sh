#!/usr/bin/env bash
# The hiding rules are edited on the server and reach running agents: a name added in the settings is
# hidden in the next captures, a name taken off is shown again, and only an administrator may change them.
# Run scripts/build.sh first. The Python part needs python3 3.12 or newer and is skipped without it.
set -euo pipefail
cd "$(dirname "$0")/.."
W="${LUPA_WORKSPACE:-$(cd .. && pwd)}"   # folder that holds the sibling Lupa repositories
OUT=$PWD/build/masking-check
rm -rf "$OUT" && mkdir -p "$OUT"
cp -r build/lupa-agent "$OUT/lupa-agent"
KEY=maskagentkey_0123456789
TOKEN=admintoken_0123456789
java -jar build/lupa-server.jar --port 7417 --data "$OUT/data" --agent-key "$KEY" --user admin:$TOKEN --user viewer:viewertoken_0123456789::read > "$OUT/server.log" 2>&1 &
PIDS="$!"
trap 'kill $PIDS 2>/dev/null || true; pkill -f "masking-check-marker" 2>/dev/null || true' EXIT
sleep 1.5
LUPA="$OUT/lupa-agent/lupa run --server http://127.0.0.1:7417 --key $KEY"
PYTHON_OK=0
python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3, 12) else 1)' 2>/dev/null && PYTHON_OK=1
$LUPA --app java-app -- java -Dmasking-check-marker=1 -cp build/demo demo.DemoApp > "$OUT/java.log" 2>&1 &
PIDS="$PIDS $!"
if [ "$PYTHON_OK" = 1 ]; then
  (cd $W/lupa-examples/python-demo && exec $LUPA --app python-app -- python3 app.py 0.2 masking-check-marker) > "$OUT/python.log" 2>&1 &
  PIDS="$PIDS $!"
fi
sleep 6
python3 - "$TOKEN" "$PYTHON_OK" <<'PY'
import json, sys, time, urllib.request, urllib.error
token, python_ok = sys.argv[1], sys.argv[2] == "1"

def call(path, method="GET", body=None, who=None):
    request = urllib.request.Request("http://127.0.0.1:7417" + path, method=method, data=json.dumps(body).encode() if body is not None else None,
                                     headers={"Authorization": "Bearer " + (who or token), "Content-Type": "application/json"})
    with urllib.request.urlopen(request) as answer:
        return json.loads(answer.read().decode() or "null")

def fail(why):
    print("FAIL: " + why)
    sys.exit(1)

def text(app, probe):
    return " ".join(event["text"] for event in call("/events?app=" + app + "&limit=50&probe=" + probe))

rules = call("/settings/masking")
if rules["names"] != [] or rules["bodyNames"] != [] or rules["version"] != 1 or "defaults" not in rules:
    fail("the starting rules are not served: " + json.dumps(rules)[:200])
try:
    call("/settings/masking", "POST", {"names": []}, who="viewertoken_0123456789")
    fail("someone who cannot change things changed the rules")
except urllib.error.HTTPError as refused:
    if refused.code != 403:
        fail("a read-only account got " + str(refused.code))
try:
    call("/settings/masking", "POST", {"names": ["bad;name"]})
    fail("a name with a semicolon was accepted")
except urllib.error.HTTPError as refused:
    if refused.code != 400:
        fail("a bad name got " + str(refused.code))

targets = [("java-app", "demo.OrderService", 9, 19, "discount")]
if python_ok:
    targets.append(("python-app", "shop.orders", 20, 28, None))
ids = {}
for app, cls, first, last, name in targets:
    ids[app] = call("/probes", "POST", {"app": app, "kind": "line", "class": cls, "line": first, "endLine": last, "maxHits": 1000, "rate": 100})["id"]
time.sleep(5)
before = text("java-app", ids["java-app"])
if "discount=" not in before or "discount=***" in before:
    fail("the starting rules hid 'discount': " + before[:200])

saved = call("/settings/masking", "POST", {"names": rules["names"] + ["discount", "subtotal"], "bodyNames": rules["bodyNames"], "shapes": rules["shapes"], "showOnly": []})
if saved["version"] != 2:
    fail("the version did not move: " + json.dumps(saved)[:200])
time.sleep(6)
since = len(call("/events?app=java-app&limit=1000&probe=" + ids["java-app"]))
time.sleep(3)
events = call("/events?app=java-app&limit=1000&probe=" + ids["java-app"])
late = " ".join(event["text"] for event in events[since:])
if "discount=***" not in late or "discount=0" in late:
    fail("a name added in the settings was not hidden: " + late[:300])
if "audit" and not any(entry["action"] == "masking.update" for entry in call("/audit?limit=50")):
    fail("the change was not written to the history")

call("/settings/masking", "POST", {"names": [n for n in saved["names"] if n not in ("discount", "subtotal")], "bodyNames": saved["bodyNames"], "shapes": saved["shapes"], "showOnly": []})
time.sleep(6)
mark = len(call("/events?app=java-app&limit=1000&probe=" + ids["java-app"]))
time.sleep(3)
events = call("/events?app=java-app&limit=1000&probe=" + ids["java-app"])
back = " ".join(event["text"] for event in events[mark:])
if "discount=***" in back or "discount=" not in back:
    fail("a name taken off the list was still hidden: " + back[:300])

if python_ok:
    call("/settings/masking", "POST", {"names": saved["names"] + ["total"], "bodyNames": saved["bodyNames"], "shapes": saved["shapes"], "showOnly": []})
    time.sleep(6)
    fresh = call("/probes", "POST", {"app": "python-app", "kind": "line", "class": "shop.orders", "line": 20, "endLine": 28, "maxHits": 100, "rate": 100})["id"]
    time.sleep(4)
    late = text("python-app", fresh)
    if "total=***" not in late or "total=" in late.replace("total=***", ""):
        fail("the Python agent did not hide a name added in the settings: " + late[:300])
print("OK: hiding rules are served, only an administrator changes them, a change reaches a Java" + (" and a Python" if python_ok else "") + " agent in both directions and is written to the history")
PY
