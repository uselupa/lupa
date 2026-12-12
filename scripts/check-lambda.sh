#!/usr/bin/env bash
# Checks that a block watch can tell a lambda that was called from one that was not: the body of a
# lambda reports as "LambdaDemo.lambda:LINE", and only when it really runs. Run scripts/build.sh first.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$PWD/build/lambda-check
rm -rf "$OUT" && mkdir -p "$OUT/home"
export HOME="$OUT/home"
KEY=lambdakey_0123456789
TOKEN=admintoken_0123456789
java -jar build/lupa-server.jar --port 7426 --data "$OUT/data" --agent-key "$KEY" --user admin:$TOKEN > "$OUT/server.log" 2>&1 &
PIDS="$!"
trap 'kill $PIDS 2>/dev/null || true; pkill -f "lambda-check-marker" 2>/dev/null || true' EXIT
sleep 1.5
build/lupa-agent/lupa run --server http://127.0.0.1:7426 --key $KEY --app lambda-demo -- \
  java -Dlambda-check-marker=1 -cp build/demo demo.LambdaDemo > "$OUT/app.log" 2>&1 &
PIDS="$PIDS $!"
sleep 6
python3 - "$TOKEN" <<'PY'
import collections, json, sys, time, urllib.request
token = sys.argv[1]

def call(path, method="GET", body=None):
    request = urllib.request.Request("http://127.0.0.1:7426" + path, method=method, data=json.dumps(body).encode() if body else None,
                                     headers={"Authorization": "Bearer " + token})
    with urllib.request.urlopen(request) as answer:
        return json.loads(answer.read().decode() or "null")

def fail(why):
    print("FAIL: " + why)
    sys.exit(1)

probe = call("/probes", "POST", {"app": "lambda-demo", "kind": "line", "class": "demo.LambdaDemo", "line": 13, "endLine": 24,
                                 "maxHits": 1000, "rate": 1000})["id"]
time.sleep(12)
count = collections.Counter(event["location"] for event in call("/events?app=lambda-demo&limit=1000&probe=" + probe))
if not count.get("LambdaDemo:13") or not count.get("LambdaDemo:14"):
    fail("the lines that hand the lambdas over should be captured: " + json.dumps(count))
if count.get("LambdaDemo.lambda:13"):
    fail("a lambda that is never called was reported as called: " + json.dumps(count))
if not count.get("LambdaDemo.lambda:14"):
    fail("a lambda written on its line and called was not reported: " + json.dumps(count))
if count.get("LambdaDemo.lambda:17") or count.get("LambdaDemo:17"):
    fail("the body of a block lambda that is never called was reported: " + json.dumps(count))
if not count.get("LambdaDemo.lambda:21"):
    fail("the body of a block lambda that is called was not reported: " + json.dumps(count))
print("OK: a lambda body is reported only when it runs, and the report says it came from the lambda")
PY
