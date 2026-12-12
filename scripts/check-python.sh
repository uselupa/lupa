#!/usr/bin/env bash
# Tries the Python agent against a real server: line, block, conditional and exception watches on the
# Python demo, masking, the module list, the outline, source lookup and removal.
# Run scripts/build.sh first. Needs Python 3.12 or newer as python3.
set -euo pipefail
cd "$(dirname "$0")/.."
W="${LUPA_WORKSPACE:-$(cd .. && pwd)}"   # folder that holds the sibling Lupa repositories
python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3, 12) else 1)' || { echo "SKIP: python3 is older than 3.12"; exit 0; }
OUT=build/python-check
rm -rf "$OUT" && mkdir -p "$OUT"
KEY=pythonkey_0123456789
TOKEN=admintoken_0123456789
java -jar build/lupa-server.jar --port 7412 --data "$OUT/data" --agent-key "$KEY" --user admin:$TOKEN --sources $W/lupa-examples/python-demo > "$OUT/server.log" 2>&1 &
PIDS="$!"
trap 'kill $PIDS 2>/dev/null || true' EXIT
sleep 1.5
# nothing is hidden until somebody lists names on the Settings page: do that first, as an owner would
curl -sf --noproxy '*' -o /dev/null -X POST -H "Authorization: Bearer $TOKEN" -d '{"names":["email","card_number"]}' http://127.0.0.1:7412/settings/masking || { echo "FAIL: the hiding rules could not be set"; exit 1; }
(cd $W/lupa-examples/python-demo && LUPA_SERVER=http://127.0.0.1:7412 LUPA_APP=shop LUPA_AGENT_KEY="$KEY" PYTHONPATH="$W/lupa-agent-python" \
  exec python3 -m lupa_agent app.py 0.1) > "$OUT/demo.log" 2>&1 &
PIDS="$PIDS $!"
sleep 4
PYTHONPATH=$W/lupa-agent-python python3 - "$TOKEN" "$OUT" <<'PY'
import json, sys, time, urllib.request
token, out = sys.argv[1], sys.argv[2]
base = "http://127.0.0.1:7412"

def call(path, method="GET", body=None):
    request = urllib.request.Request(base + path, method=method, data=json.dumps(body).encode() if body else None,
                                     headers={"Authorization": "Bearer " + token})
    with urllib.request.urlopen(request) as answer:
        text = answer.read().decode()
        return json.loads(text) if text.strip() else None

def fail(why):
    print("FAIL: " + why)
    sys.exit(1)

def watch(**spec):
    return call("/probes", "POST", dict(app="shop", **spec))["id"]

apps = call("/apps")
if not any(app["app"] == "shop" and app["agents"][0]["online"] for app in apps):
    fail("the Python demo did not connect: " + json.dumps(apps))
if "shop.orders" not in call("/classes?app=shop&q=orders"):
    fail("the module list does not have shop.orders")
if "app" not in call("/classes?app=shop&q=app"):
    fail("the script itself is not in the module list")
block = watch(kind="line", **{"class": "shop.orders"}, line=20, endLine=28, maxHits=60)
when = watch(kind="line", **{"class": "shop.orders"}, line=26, when='order.quantity >= 5 && order.customer_id != null', maxHits=3)
errors = watch(kind="exception", **{"class": "shop.coupons"}, maxHits=2)
moved = watch(kind="line", **{"class": "shop.orders"}, line=19, maxHits=1)
nowhere = watch(kind="line", **{"class": "shop.orders"}, line=3)
missing = watch(kind="line", **{"class": "shop.nothing"}, line=3)
script = watch(kind="line", **{"class": "app"}, line=24, maxHits=1)
call("/describe?app=shop&class=shop.orders")
time.sleep(8)
probes = {probe["id"]: probe for probe in call("/probes")}
note = lambda probe_id: probes[probe_id]["agents"][0]["note"] if probes[probe_id]["agents"] else ""
events = lambda probe_id: call("/events?app=shop&limit=500&probe=" + probe_id)
lines = {int(event["location"].split(":")[1]) for event in events(block)}
if not {20, 21, 22, 24, 26, 27, 28} <= lines or 19 in lines:
    fail("the block watch reported lines " + str(sorted(lines)))
if "9 lines" not in note(block):
    fail("the block watch says: " + note(block))
held = events(when)
if len(held) != 3 or any("quantity=5" not in event["text"] for event in held):
    fail("the condition let through: " + json.dumps(held)[:300])
caught = events(errors)
places = [event["location"] for event in caught]
if places != ["coupons.lookup:17", "coupons.apply:10"] * 2:
    fail("the exception watch reported " + str(places))
if not caught[0]["text"].startswith("ValueError: unknown coupon | ") or 'code="WELC0ME5"' not in caught[0]["text"]:
    fail("the exception text is " + caught[0]["text"][:200])
if "watching line 20" not in note(moved) or len(events(moved)) != 1:
    fail("a watch on a line without code was not moved: " + note(moved))
if "no code" not in note(nowhere) or "not loaded" not in note(missing):
    fail("wrong notes: " + note(nowhere) + " / " + note(missing))
if len(events(script)) != 1 or not events(script)[0]["location"].startswith("app:"):
    fail("the script's own line was not captured")
everything = "\n".join(event["text"] for event in call("/events?app=shop&limit=1000"))
for secret in ("@example.com", "4111 1111 1111 1111", "4111111111111111"):
    if secret in everything:
        fail("a captured value shows " + secret)
if 'email="***"' not in everything or "card_number=***" not in everything:
    fail("masking marks are missing")
outline = call("/describe?app=shop&class=shop.orders")
names = [method["name"] for method in outline.get("methods", [])]
if "OrderService.process" not in names:
    fail("the outline has " + str(names))
source = call("/source?app=shop&class=shop.orders")
if not source.get("found") or source["file"] != "shop/orders.py":
    fail("the source was not found: " + json.dumps(source)[:200])
# removing a watch stops it at once
steady = watch(kind="line", **{"class": "shop.orders"}, line=21, maxHits=1000, rate=100)
time.sleep(5)
before = len(events(steady))
call("/probes/" + steady, "DELETE")
time.sleep(5)
after = len(call("/events?app=shop&limit=1000&probe=" + steady))
time.sleep(3)
if before < 10 or len(call("/events?app=shop&limit=1000&probe=" + steady)) != after:
    fail("a removed watch kept reporting (" + str(before) + " before, " + str(after) + " after)")
print("OK: Python line, block, conditional and exception watches work; secrets are masked; modules, outline and source are served; a removed watch stops")
PY
grep -q 'order .* charged ok' "$OUT/demo.log" || { echo "FAIL: the demo stopped working"; exit 1; }
grep -c 'failed: unknown coupon' "$OUT/demo.log" > /dev/null || { echo "FAIL: the demo no longer sees its own exceptions"; exit 1; }
