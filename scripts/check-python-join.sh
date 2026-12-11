#!/usr/bin/env bash
# Tries joining a Python program that is already running, with nothing done to how it was started:
# on the same machine, and the way a container runs it (own process numbers and files; needs root).
# (The first process in a container ignores a plain stop signal from outside, hence the hard kill at the end.)
# Joining needs Python 3.14 or newer in the program; without one here the check is skipped.
# PYTHON314 names the interpreter (default: python3.14). Run scripts/build.sh first.
set -euo pipefail
cd "$(dirname "$0")/.."
W="${LUPA_WORKSPACE:-$(cd .. && pwd)}"   # folder that holds the sibling Lupa repositories
PY=${PYTHON314:-$(command -v python3.14 || true)}
if [ -z "$PY" ] || ! "$PY" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 14) and hasattr(sys, "remote_exec") else 1)' 2>/dev/null; then
  echo "SKIPPED: no Python 3.14 or newer here (set PYTHON314 to one)"
  exit 0
fi
OUT=$PWD/build/python-join-check
rm -rf "$OUT" && mkdir -p "$OUT/data"
TOKEN=admintoken_0123456789
java -jar build/lupa-server.jar --port 7419 --data "$OUT/data" --user admin:$TOKEN > "$OUT/server.log" 2>&1 &
PIDS="$!"
trap 'kill $PIDS 2>/dev/null || true; pkill -9 -f "app.py 0.2 join-check" 2>/dev/null || true' EXIT
(cd $W/lupa-examples/python-demo && exec "$PY" app.py 0.2 join-check-plain > "$OUT/plain.log" 2>&1) &
BOXED=0
if unshare --pid --mount --uts --fork true 2>/dev/null && command -v nsenter >/dev/null; then
  BOXED=1
  unshare --pid --mount --uts --fork --mount-proc bash -c \
    "mount -t tmpfs tmpfs /tmp && mount -t tmpfs tmpfs '$OUT/data' && echo box-py > /tmp/hostname && mount --bind /tmp/hostname /etc/hostname && hostname box-py && cd $W/lupa-examples/python-demo && exec '$PY' app.py 0.2 join-check-boxed" > "$OUT/boxed.log" 2>&1 &
disown
fi
sleep 3
python3 - "$TOKEN" "$BOXED" <<'PY'
import json, sys, time, urllib.request
token, boxed = sys.argv[1], sys.argv[2] == "1"

def call(path, method="GET", body=None):
    request = urllib.request.Request("http://127.0.0.1:7419" + path, method=method, data=json.dumps(body).encode() if body else None,
                                     headers={"Authorization": "Bearer " + token})
    try:
        with urllib.request.urlopen(request) as answer:
            return answer.status, json.loads(answer.read().decode() or "null")
    except urllib.error.HTTPError as refused:
        return refused.code, json.loads(refused.read().decode() or "null")

def fail(why):
    print("FAIL: " + why)
    sys.exit(1)

def join(process, app):
    if not process.get("joinable") or process.get("connected"):
        fail("not offered for joining: " + json.dumps(process))
    status, answer = call("/discover", "POST", {"pid": process["pid"], "app": app})
    if status != 201:
        fail("%s was not joined: %s %s" % (app, status, answer))
    for _ in range(20):
        time.sleep(0.5)
        apps = {one["app"]: one for one in call("/apps")[1]}
        if app in apps and any(agent["online"] for agent in apps[app]["agents"]):
            break
    else:
        fail(app + " did not report in")
    probe = call("/probes", "POST", {"app": app, "kind": "line", "class": "shop.orders", "line": 20, "endLine": 28, "maxHits": 20})[1]["id"]
    time.sleep(5)
    if len(call("/events?app=%s&limit=50&probe=%s" % (app, probe))[1]) < 5:
        fail(app + " was joined but not watched")
    return apps[app]["agents"][0]

python = [process for process in call("/discover")[1]["processes"] if process["language"] == "python" and process["name"] == "app"]
plain = [process for process in python if not process.get("at")]
if len(plain) != 1 or plain[0]["version"] < "3.14":
    fail("the running Python program was not listed with its version: " + json.dumps(python))
join(plain[0], "py-plain")
if boxed:
    inside = [process for process in python if process.get("at") == "box-py"]
    if len(inside) != 1 or inside[0]["inner"] != 1:
        fail("the Python program in a container was not listed: " + json.dumps(python))
    agent = join(inside[0], "py-boxed")
    if agent["pid"] != 1 or agent["host"] != "box-py":
        fail("the instance does not carry the container's own name and process number: " + json.dumps(agent))
after = [process for process in call("/discover")[1]["processes"] if process["language"] == "python" and process["name"] == "app"]
if not all(process["connected"] for process in after):
    fail("a joined program is still offered as waiting: " + json.dumps(after))
print("OK: a running Python 3.14 program was joined without a restart and watched" + (", also one with its own process numbers and files" if boxed else " (the container part was skipped: it needs root)"))
PY
grep -q 'charged ok' "$OUT/plain.log" || { echo "FAIL: the Python demo did not keep running"; exit 1; }
