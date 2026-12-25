#!/usr/bin/env bash
# Checks that a block watch keeps calls apart that run at the same time: threads, a lambda on the first line and
# a call that calls itself, in Java and in Python, and Python coroutines. Run scripts/build.sh first.
# Needs Python 3.12 or newer as python3; without it only the Java part runs.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$PWD/build/runs-check
rm -rf "$OUT" && mkdir -p "$OUT/classes" "$OUT/python" "$OUT/home"
export HOME="$OUT/home"
KEY=runskey_0123456789
TOKEN=admintoken_0123456789
java -jar build/lupa-server.jar --port 7436 --data "$OUT/data" --agent-key "$KEY" --user admin:$TOKEN > "$OUT/server.log" 2>&1 &
PIDS="$!"
trap 'kill $PIDS 2>/dev/null || true; pkill -f "runs-check-marker" 2>/dev/null || true' EXIT
sleep 1.5

cat > "$OUT/Orders.java" <<'JAVA'
package shop;

import java.util.List;

public class Orders {
    static int handle(int order) throws Exception {
        int price = order * 10;
        Thread.sleep(30);
        int tax = price / 10;
        int total = price + tax;
        return total;
    }

    static int lambdaFirst(int order) {
        List.of(1, 2, 3).forEach(one -> System.identityHashCode(one + order));
        int price = order * 10;
        return price;
    }

    static int down(int order) {
        int left = order - 1;
        int below = left > 0 ? down(left) : 0;
        return below + order;
    }

    public static void main(String[] arguments) throws Exception {
        for (int round = 0; ; round++) {
            Thread[] threads = new Thread[3];
            for (int i = 0; i < 3; i++) {
                int order = round * 3 + i;
                threads[i] = new Thread(() -> {
                    try {
                        handle(order);
                    } catch (Exception interrupted) {
                        Thread.currentThread().interrupt();
                    }
                });
                threads[i].start();
            }
            for (Thread thread : threads) {
                thread.join();
            }
            lambdaFirst(round);
            down(3);
            Thread.sleep(400);
        }
    }
}
JAVA
cat > "$OUT/python/orders.py" <<'PYTHON'
import asyncio
import threading
import time


def handle(order):
    price = order * 10
    time.sleep(0.03)
    tax = price // 10
    total = price + tax
    return total


def lambda_first(order):
    items = sorted([3, 1, 2], key=lambda item: item + order)
    total = sum(item * order for item in items)
    return total


def down(order):
    left = order - 1
    below = down(left) if left > 0 else 0
    return below + order


async def fetch(order):
    price = order * 10
    await asyncio.sleep(0.03)
    tax = price // 10
    return price + tax


async def together(first):
    await asyncio.gather(fetch(first), fetch(first + 1), fetch(first + 2))


if __name__ == "__main__":
    for round in range(10_000):
        threads = [threading.Thread(target=handle, args=(round * 3 + i,)) for i in range(3)]
        for thread in threads:
            thread.start()
        for thread in threads:
            thread.join()
        lambda_first(round)
        down(3)
        asyncio.run(together(round * 3))
        time.sleep(0.4)
PYTHON

javac -g -d "$OUT/classes" "$OUT/Orders.java"
build/lupa-agent/lupa run --server http://127.0.0.1:7436 --key $KEY --app runs-java -- \
  java -Druns-check-marker=1 -cp "$OUT/classes" shop.Orders > "$OUT/java.log" 2>&1 &
PIDS="$PIDS $!"
APPS=runs-java
if python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3, 12) else 1)'; then
  (cd "$OUT/python" && LUPA_SERVER=http://127.0.0.1:7436 LUPA_APP=runs-python LUPA_AGENT_KEY="$KEY" PYTHONPATH="$OUT/../lupa-agent/python" \
    exec python3 -m lupa_agent orders.py) > "$OUT/python.log" 2>&1 &
  PIDS="$PIDS $!"
  APPS="$APPS runs-python"
else
  echo "SKIP: python3 is older than 3.12, only Java is checked"
fi
sleep 5
python3 - "$TOKEN" "$OUT" $APPS <<'PY'
import collections, json, sys, time, urllib.request
token, out, apps = sys.argv[1], sys.argv[2], sys.argv[3:]

def call(path, method="GET", body=None):
    request = urllib.request.Request("http://127.0.0.1:7436" + path, method=method, data=json.dumps(body).encode() if body else None,
                                     headers={"Authorization": "Bearer " + token})
    with urllib.request.urlopen(request) as answer:
        return json.loads(answer.read().decode() or "null")

failed = []

def check(name, holds, seen):
    print(("  ok    " if holds else "  FAIL  ") + name + ("" if holds else ": " + str(seen)[:600]))
    if not holds:
        failed.append(name)

def block(file, begins, ends):
    """The lines from the one after the line with `begins` to the next one with `ends`."""
    lines = open(out + "/" + file).read().split("\n")
    first = next(i for i, text in enumerate(lines) if begins in text) + 1
    last = next(i for i in range(first, len(lines)) if ends in lines[i])
    return first + 1, last + 1

specs = {}
for app in apps:
    java = app == "runs-java"
    names = {"handle": "handle(", "lambda": "lambdaFirst(" if java else "lambda_first(", "down": "down("}
    if not java:
        names["fetch"] = "fetch("
    for name, begins in names.items():
        first, last = block("Orders.java" if java else "python/orders.py", ("static int " if java else "def ") + begins, "return ")
        specs[app, name] = (first, last, call("/probes", "POST", {"app": app, "kind": "line", "class": "shop.Orders" if java else "orders",
                                                                    "line": first, "endLine": last, "maxHits": 1000, "rate": 1000})["id"])
time.sleep(9)
for app in apps:
    call("/probes/" + specs[app, "handle"][2], "DELETE")
for (app, name), (first, last, probe) in specs.items():
    runs = collections.OrderedDict()
    for event in call("/events?app=" + app + "&limit=1000&probe=" + probe):
        runs.setdefault(event.get("run"), []).append(event)
    # The first calls may have begun before the watch was set, and the last ones may still be under way.
    ended = list(runs.values())[:-3]
    whole = ended[3:]
    lines = {tuple(dict.fromkeys(int(event["location"].split(":")[1]) - first for event in events)) for events in whole}
    label = app[5:] + " " + name
    check(label + ": every capture has a run", None not in runs and len(whole) >= 3, len(runs))
    check(label + ": every run has every line of its call", lines == {tuple(range(last - first + 1))}, lines)
    if name in ("handle", "fetch"):
        mixed = [events for events in ended if len({text for event in events for text in event["text"].split("  ") if text.startswith("order=")}) != 1]
        check(label + ": every run has the values of one order", not mixed, mixed[:1])
sys.exit(1 if failed else 0)
PY
echo "PASS: calls that run at the same time are separate runs"
