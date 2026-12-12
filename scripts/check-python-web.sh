#!/usr/bin/env bash
# Tries the Python agent under the web frameworks people use: FastAPI on uvicorn with two worker
# processes, and Django on its reloading development server and on gunicorn with two workers.
# Run scripts/build.sh first. Needs Python 3.12 or newer with django, fastapi, uvicorn and gunicorn;
# PYTHON names the interpreter (default python3). Without them the check is skipped.
set -euo pipefail
cd "$(dirname "$0")/.."
W="${LUPA_WORKSPACE:-$(cd .. && pwd)}"   # folder that holds the sibling Lupa repositories
PY=${PYTHON:-python3}
"$PY" -c 'import sys, django, fastapi, uvicorn, gunicorn; sys.exit(0 if sys.version_info >= (3, 12) else 1)' 2>/dev/null \
  || { echo "SKIP: $PY needs Python 3.12+ with django, fastapi, uvicorn and gunicorn"; exit 0; }
OUT=$PWD/build/python-web-check
rm -rf "$OUT" && mkdir -p "$OUT"
export LUPA_SERVER=http://127.0.0.1:7413 LUPA_AGENT_KEY=pywebkey_0123456789 PYTHONPATH=$W/lupa-agent-python
export DATABASE_URL=postgres://admin:s3cr3t-in-env@db.internal/shop DEMO_DB=$OUT/demo.sqlite3
TOKEN=admintoken_0123456789
java -jar build/lupa-server.jar --port 7413 --data "$OUT/data" --agent-key "$LUPA_AGENT_KEY" --user admin:$TOKEN > "$OUT/server.log" 2>&1 &
PIDS="$!"
trap 'kill $PIDS 2>/dev/null || true; pkill -f "uvicorn main:app --port 8101" 2>/dev/null || true; pkill -f "manage.py runserver 8102" 2>/dev/null || true; pkill -f "gunicorn shopsite.wsgi" 2>/dev/null || true' EXIT
sleep 1.5
# nothing is hidden until somebody lists names on the Settings page: do that first, as an owner would
curl -sf --noproxy '*' -o /dev/null -X POST -H "Authorization: Bearer $TOKEN" -d '{"names":["password","email","authorization","cookie","sessionid"]}' http://127.0.0.1:7413/settings/masking || { echo "FAIL: the hiding rules could not be set"; exit 1; }
(cd $W/lupa-examples/fastapi-demo && LUPA_APP=fastapi exec "$PY" -m lupa_agent -m uvicorn main:app --port 8101 --workers 2) > "$OUT/uvicorn.log" 2>&1 &
(cd $W/lupa-examples/django-demo && "$PY" manage.py migrate --run-syncdb > "$OUT/migrate.log" 2>&1 \
  && LUPA_APP=django-dev exec "$PY" -m lupa_agent manage.py runserver 8102) > "$OUT/runserver.log" 2>&1 &
(cd $W/lupa-examples/django-demo && LUPA_APP=django-gunicorn exec "$PY" -m lupa_agent -m gunicorn shopsite.wsgi -w 2 -b 127.0.0.1:8103) > "$OUT/gunicorn.log" 2>&1 &
sleep 9
"$PY" - "$TOKEN" <<'PY'
import json, sys, time, urllib.parse, urllib.request
token = sys.argv[1]
base = "http://127.0.0.1:7413"

def call(path, method="GET", body=None):
    request = urllib.request.Request(base + path, method=method, data=json.dumps(body).encode() if body else None,
                                     headers={"Authorization": "Bearer " + token})
    with urllib.request.urlopen(request) as answer:
        text = answer.read().decode()
        return json.loads(text) if text.strip() else None

def hit(url, data=None, json_body=None):
    headers = {"Cookie": "sessionid=cookie-secret-123", "Authorization": "Bearer sk-live-abcdef123456"}
    if json_body is not None:
        data, headers["Content-Type"] = json.dumps(json_body).encode(), "application/json"
    elif data is not None:
        data = urllib.parse.urlencode(data).encode()
    try:
        with urllib.request.urlopen(urllib.request.Request(url, data=data, headers=headers)) as answer:
            return json.loads(answer.read().decode())
    except urllib.error.HTTPError as refused:
        return {"status": refused.code}

def fail(why):
    print("FAIL: " + why)
    sys.exit(1)

def watch(app, **spec):
    return call("/probes", "POST", dict(app=app, **spec))["id"]

def online(app):
    return sum(1 for item in call("/apps") if item["app"] == app for agent in item["agents"] if agent["online"])

def texts(app, probe):
    return [event for event in call("/events?app=" + urllib.parse.quote(app) + "&limit=500&probe=" + probe)]

order = {"customer_id": "VIP-7", "unit_price": 40, "quantity": 5, "email": "a@example.com"}
# the views of the two Django servers load on the first request
for port in (8102, 8103):
    for _ in range(6):
        hit("http://127.0.0.1:%d/orders/recent/" % port)
time.sleep(3)
counts = {app: online(app) for app in ("fastapi", "django-dev", "django-gunicorn")}
if counts != {"fastapi": 2, "django-dev": 1, "django-gunicorn": 2}:
    fail("instances that serve requests, and only those, should be online: " + json.dumps(counts))

fast_block = watch("fastapi", kind="line", **{"class": "main"}, line=43, endLine=52, maxHits=200)
fast_sync = watch("fastapi", kind="line", **{"class": "main"}, line=57, maxHits=200, rate=100)
fast_errors = watch("fastapi", kind="exception", **{"class": "main"}, maxHits=50)
dev_block = watch("django-dev", kind="line", **{"class": "orders.views"}, line=29, endLine=38, maxHits=200)
dev_errors = watch("django-dev", kind="exception", **{"class": "orders.views"}, maxHits=20)
dev_query = watch("django-dev", kind="line", **{"class": "orders.views"}, line=46, maxHits=20)
gun_line = watch("django-gunicorn", kind="line", **{"class": "orders.views"}, line=46, maxHits=200, rate=100)
time.sleep(5)

for _ in range(3):
    if hit("http://127.0.0.1:8101/orders", json_body=order).get("total") != 80.0:
        fail("the FastAPI demo answered wrongly")
hit("http://127.0.0.1:8101/orders", json_body=dict(order, coupon="WELC0ME5"))
# As with gunicorn below, the operating system picks the worker: keep asking until both uvicorn
# workers have served the watched endpoint.
for round_ in range(40):
    for number in range(10):
        hit("http://127.0.0.1:8101/orders/%d" % (900 + number))
    time.sleep(0.5)
    reports = [agent["hits"] for probe in call("/probes?app=fastapi") if probe["id"] == fast_sync for agent in probe["agents"]]
    if round_ >= 2 and len(reports) == 2 and min(reports) > 0:
        break
if hit("http://127.0.0.1:8102/orders/?ref=mail", data=dict(order, password="hunter2")).get("total") != 80.0:
    fail("the Django demo answered wrongly")
hit("http://127.0.0.1:8102/orders/", data=dict(order, coupon="WELC0ME5"))
before = hit("http://127.0.0.1:8102/orders/recent/")
# Which worker takes a request is up to the operating system, and a worker that has not served one
# yet imports the views on its first. Keep asking until both have had the chance to report.
for _ in range(40):
    for _ in range(10):
        hit("http://127.0.0.1:8103/orders/recent/")
    time.sleep(0.5)
    reports = [agent["hits"] for probe in call("/probes?app=django-gunicorn") for agent in probe["agents"]]
    if len(reports) == 2 and min(reports) > 0:
        break
time.sleep(4)

events = texts("fastapi", fast_block)
if not any(event["location"] == "main:44" and "order=OrderIn{customer_id=\"VIP-7\"" in event["text"] and "authorization=***" in event["text"] for event in events):
    fail("the async FastAPI endpoint was not captured as expected: " + json.dumps(events[:2])[:400])
workers = {event["agent"] for event in texts("fastapi", fast_sync)}
if len(workers) != 2:
    fail("captures should come from both uvicorn workers, came from " + str(len(workers)))
raised = [event["text"] for event in texts("fastapi", fast_errors)]
if not any(text.startswith("KeyError: 'unknown coupon' | code=\"WELC0ME5\"") for text in raised) \
        or not any('HTTPException{status_code=404, detail="no such order"}' in text for text in raised):
    fail("FastAPI exceptions were reported as: " + json.dumps(raised[:4])[:500])

events = texts("django-dev", dev_block)
shown = " ".join(event["text"] for event in events)
for needed in ('request=WSGIRequest{method="POST", path="/orders/"', 'customer_id=list(size=1)["VIP-7"]', "password=***", 'order=Order{id=None, customer_id="VIP-7"'):
    if needed not in shown:
        fail("the Django view capture lacks " + needed + ": " + shown[:600])
raised = [event["location"] for event in texts("django-dev", dev_errors)]
if raised[:2] != ["views.coupon_value:24", "views.create_order:35"]:
    fail("the Django exception was reported at " + str(raised))
query = texts("django-dev", dev_query)
if not query or "recent=QuerySet{model=Order, not run yet}" not in query[0]["text"]:
    fail("a query set should be shown without being run: " + (query[0]["text"][:400] if query else "nothing captured"))
if before.get("queries") != 1:
    fail("watching a view changed the number of queries it runs: " + json.dumps(before))
workers = {event["agent"] for event in texts("django-gunicorn", gun_line)}
if len(workers) != 2:
    fail("captures should come from both gunicorn workers, came from " + str(len(workers)))

everything = "\n".join(event["text"] for app in ("fastapi", "django-dev", "django-gunicorn") for event in call("/events?app=" + app + "&limit=1000"))
for secret in ("s3cr3t-in-env", "cookie-secret-123", "sk-live-abcdef123456", "hunter2", "a@example.com", "DATABASE_URL"):
    if secret in everything:
        fail("a captured value shows " + secret)
print("OK: FastAPI (async and sync endpoints, two uvicorn workers) and Django (development server, gunicorn with two workers) "
      "are watched; requests, forms, models and query sets read safely; no secret from headers, cookies, forms or the environment leaked")
PY
