#!/usr/bin/env bash
# Tries connecting a Java program that runs the way a container runs it: with its own process
# numbers, its own files and its own name, so that it cannot see the agent's file and the usual
# listing does not show it. No Docker is needed: the kernel's namespaces are used directly, which
# takes root on Linux; without that the check is skipped. Run scripts/build.sh first.
set -euo pipefail
cd "$(dirname "$0")/.."
W="${LUPA_WORKSPACE:-$(cd .. && pwd)}"   # folder that holds the sibling Lupa repositories
if ! unshare --pid --mount --uts --fork true 2>/dev/null; then
  echo "SKIPPED: this needs root on Linux (unshare) to stand in for a container"
  exit 0
fi
OUT=$PWD/build/container-check
rm -rf "$OUT" && mkdir -p "$OUT/data"
TOKEN=admintoken_0123456789
java -jar build/lupa-server.jar --port 7418 --data "$OUT/data" --user admin:$TOKEN > "$OUT/server.log" 2>&1 &
PIDS="$!"
# "container" one: own process numbers, own /tmp, own name, the server's folder hidden from it, and another user than the server
unshare --pid --mount --uts --fork --mount-proc bash -c \
  "mount -t tmpfs tmpfs /tmp && mount -t tmpfs tmpfs '$OUT/data' && echo box-one > /tmp/hostname && mount --bind /tmp/hostname /etc/hostname && hostname box-one && chmod 1777 /tmp && exec setpriv --reuid 65534 --regid 65534 --clear-groups java -cp '$PWD/build/demo' demo.DemoApp" > "$OUT/one.log" 2>&1 &
PIDS="$PIDS $!"
disown
# "container" two: also its own network, where 127.0.0.1 is not this machine
unshare --pid --mount --uts --net --fork --mount-proc bash -c \
  "mount -t tmpfs tmpfs /tmp && echo box-two > /tmp/hostname && mount --bind /tmp/hostname /etc/hostname && hostname box-two && exec java -cp '$PWD/build/demo' demo.DemoApp" > "$OUT/two.log" 2>&1 &
PIDS="$PIDS $!"
disown
trap 'kill $PIDS 2>/dev/null || true; pkill -9 -f "build/demo demo.DemoApp" 2>/dev/null || true' EXIT
sleep 3
python3 - "$TOKEN" <<'PY'
import json, sys, time, urllib.request
token = sys.argv[1]

def call(path, method="GET", body=None):
    request = urllib.request.Request("http://127.0.0.1:7418" + path, method=method, data=json.dumps(body).encode() if body else None,
                                     headers={"Authorization": "Bearer " + token})
    try:
        with urllib.request.urlopen(request) as answer:
            return answer.status, json.loads(answer.read().decode() or "null")
    except urllib.error.HTTPError as refused:
        return refused.code, json.loads(refused.read().decode() or "null")

def fail(why):
    print("FAIL: " + why)
    sys.exit(1)

found = call("/discover")[1]
inside = {process.get("at"): process for process in found["processes"] if process.get("at") and process["language"] == "java"}
if set(inside) != {"box-one", "box-two"}:
    fail("the two programs in containers were not both listed: " + json.dumps(found["processes"])[:500])
one, two = inside["box-one"], inside["box-two"]
if one["inner"] != 1 or one["pid"] == 1 or one["name"] != "DemoApp" or one["connected"]:
    fail("the listing of the first is wrong: " + json.dumps(one))
status, answer = call("/discover", "POST", {"pid": two["pid"], "app": "two"})
if status != 409 or "container" not in answer.get("error", ""):
    fail("a container that cannot reach the server was not refused with the reason: %s %s" % (status, answer))
status, answer = call("/discover", "POST", {"pid": one["pid"], "app": "boxed"})
if status != 201:
    fail("the program in a container was not connected: %s %s" % (status, answer))
for _ in range(20):
    time.sleep(0.5)
    apps = {app["app"]: app for app in call("/apps")[1]}
    if "boxed" in apps and any(agent["online"] for agent in apps["boxed"]["agents"]):
        break
else:
    fail("the program in a container did not report in")
agent = apps["boxed"]["agents"][0]
if agent["host"] != "box-one" or agent["pid"] != 1:
    fail("the instance does not carry the container's own name and process number: " + json.dumps(agent))
probe = call("/probes", "POST", {"app": "boxed", "kind": "line", "class": "demo.OrderService", "line": 9, "endLine": 19, "maxHits": 20})[1]["id"]
time.sleep(6)
if len(call("/events?app=boxed&limit=50&probe=" + probe)[1]) < 5:
    fail("the program in a container was not watched")
again = [process for process in call("/discover")[1]["processes"] if process.get("at") == "box-one"][0]
if not again["connected"]:
    fail("the connected container is still offered as waiting")
print("OK: a Java program with its own process numbers and files was listed, given the agent, connected without a restart and watched; "
      "one that could not reach the server was refused with the reason")
PY
grep -q 'charged ok' "$OUT/one.log" || { echo "FAIL: the demo did not keep running"; exit 1; }
