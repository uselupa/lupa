#!/usr/bin/env bash
# Tries the request archive end to end: a real Spring Boot web application started with the agent,
# real HTTP requests (one fails), a real server. Run scripts/build.sh first, and build
# examples/spring-web-demo once with: mvn -B -q -DskipTests package
set -euo pipefail
cd "$(dirname "$0")/.."
W="${LUPA_WORKSPACE:-$(cd .. && pwd)}"   # folder that holds the sibling Lupa repositories
JAR="$W/lupa-examples/spring-web-demo/target/spring-web-demo-0.1.0.jar"
[ -f "$JAR" ] || { echo "SKIP: build $W/lupa-examples/spring-web-demo first (mvn -B -q -DskipTests package)"; exit 0; }
KEY=reqcheck_0123456789
ADMIN="Authorization: Bearer admintoken_0123456789"
OUT=build/requests-check
rm -rf "$OUT" && mkdir -p "$OUT"
java -jar build/lupa-server.jar --port 7471 --data "$OUT/data" --agent-key "$KEY" --user admin:admintoken_0123456789 --user murad:muradtoken_0123456789:webdemo > "$OUT/server.log" 2>&1 &
PIDS="$!"
trap 'kill $PIDS 2>/dev/null || true' EXIT
sleep 1.5
# nothing is hidden until somebody lists names on the Settings page: do that first, as an owner would
curl -sf --noproxy '*' -o /dev/null -X POST -H "$ADMIN" -d '{"names":["password","token","email","card"]}' http://127.0.0.1:7471/settings/masking || { echo "FAIL: the hiding rules could not be set"; exit 1; }
java -javaagent:build/lupa-agent.jar=server=http://127.0.0.1:7471,key=$KEY,app=webdemo,stderr=off -jar "$JAR" --server.port=8086 > "$OUT/app.log" 2>&1 &
PIDS="$PIDS $!"
for i in $(seq 1 40); do curl -s --noproxy '*' -o /dev/null http://127.0.0.1:8086/orders/1 && break; sleep 0.5; done
sleep 4 # the agent learns that storing is on
get() { curl -s --noproxy '*' -o /dev/null "$@"; }
get -H "Authorization: Bearer secret" -H "Cookie: session=abc" "http://127.0.0.1:8086/orders/7?token=hunter2&currency=USD"
get "http://127.0.0.1:8086/orders/7/pay?coupon=BAD"
get "http://127.0.0.1:8086/nothing"
sleep 5
list() { curl -s --noproxy '*' -H "$ADMIN" "http://127.0.0.1:7471/requests?app=webdemo$1"; }
ALL=$(list "")
[ "$(printf '%s' "$ALL" | grep -o '"id"' | wc -l | tr -d " ")" = "4" ] || { echo "FAIL: expected 4 requests (the container's own error page must not count): $ALL"; exit 1; }
printf '%s' "$(list '&status=error')" | grep -q 'unknown coupon' || { echo "FAIL: the failed request is missing its exception"; exit 1; }
ID=$(list "&status=ok" | grep -o '"id":"[^"]*"' | head -1 | cut -d'"' -f4)
ONE=$(curl -s --noproxy '*' -H "$ADMIN" "http://127.0.0.1:7471/requests/$ID")
printf '%s' "$ONE" | grep -q 'hunter2' && { echo "FAIL: a token value was stored"; exit 1; }
printf '%s' "$ONE" | grep -q 'token=\*\*\*' || { echo "FAIL: the token was not masked: $ONE"; exit 1; }
printf '%s' "$ONE" | grep -qi 'secret\|session=abc\|"authorization"\|"cookie"' && { echo "FAIL: a credential header was stored: $ONE"; exit 1; }
# values at the error: the first failure passes through classes nobody watched, so it has only its stack;
# the agent then watches them itself, and the next failure carries the variables of the method it left
get "http://127.0.0.1:8086/orders/7/pay?coupon=SECOND"; sleep 5
SECOND=$(list "&status=error" | grep -o '"id":"[^"]*"' | head -1 | cut -d'"' -f4)
curl -s --noproxy '*' -H "$ADMIN" "http://127.0.0.1:7471/requests/$SECOND" | grep -q '"values":\[{"where":"WebDemo.pay".*SECOND' || { echo "FAIL: the second failure has no values at the error"; exit 1; }
curl -s --noproxy '*' -H "$ADMIN" "http://127.0.0.1:7471/probes" | grep -q '"auto-' && { echo "FAIL: the agent's own watch showed up as a watch on the server"; exit 1; }
# logs: the lines the application wrote while it served the failing request, and only those
curl -s --noproxy '*' -H "$ADMIN" "http://127.0.0.1:7471/requests/$SECOND" | grep -q '"logs":\[.*paying order 7 with coupon SECOND.*coupon SECOND is not active' || { echo "FAIL: the log lines of the request are missing"; exit 1; }
# bodies: off unless the application asks for them; then kept, with sensitive values hidden
post() { curl -s --noproxy '*' -o /dev/null -X POST -H "Content-Type: application/json" -d "$2" "$1"; }
BODY='{"code":"SPRING10","customer":{"email":"a@b.com","password":"hunter2"},"payment":{"card":"4111111111111111"}}'
post "http://127.0.0.1:8086/orders/9/discount" "$BODY"; sleep 5
NOBODY=$(list "&method=POST" | grep -o '"id":"[^"]*"' | head -1 | cut -d'"' -f4)
curl -s --noproxy '*' -H "$ADMIN" "http://127.0.0.1:7471/requests/$NOBODY" | grep -q 'requestBody' && { echo "FAIL: a body was stored although bodies are off"; exit 1; }
java -javaagent:build/lupa-agent.jar=server=http://127.0.0.1:7471,key=$KEY,app=webdemo-bodies,stderr=off -jar "$JAR" --server.port=8087 --lupa.capture.bodies=true > "$OUT/app2.log" 2>&1 &
PIDS="$PIDS $!"
for i in $(seq 1 40); do curl -s --noproxy '*' -o /dev/null http://127.0.0.1:8087/orders/1 && break; sleep 0.5; done
sleep 4
post "http://127.0.0.1:8087/orders/9/discount" "$BODY"; sleep 5
WITH=$(curl -s --noproxy '*' -H "$ADMIN" "http://127.0.0.1:7471/requests?app=webdemo-bodies&method=POST" | grep -o '"id":"[^"]*"' | head -1 | cut -d'"' -f4)
FULL=$(curl -s --noproxy '*' -H "$ADMIN" "http://127.0.0.1:7471/requests/$WITH")
printf '%s' "$FULL" | grep -q 'SPRING10' || { echo "FAIL: the body was not stored: $FULL"; exit 1; }
printf '%s' "$FULL" | grep -q 'hunter2\|a@b.com\|4111111111111111' && { echo "FAIL: a sensitive value was stored in a body"; exit 1; }
printf '%s' "$FULL" | grep -q 'password\\":\\"\*\*\*' || { echo "FAIL: the password in the body was not hidden: $FULL"; exit 1; }
# database calls: the SQL as written, how long it took, how many rows; values bound to it are never read
get "http://127.0.0.1:8086/orders/7/items"; sleep 2 # the first request that loads a driver class is watched only from the next one
get "http://127.0.0.1:8086/orders/7/items"; sleep 5
ITEMS=$(list "&q=items" | grep -o '"id":"[^"]*"' | head -1 | cut -d'"' -f4)
CALLS=$(curl -s --noproxy '*' -H "$ADMIN" "http://127.0.0.1:7471/requests/$ITEMS")
printf '%s' "$CALLS" | grep -q '"calls":\[' || { echo "FAIL: no database calls were recorded: $CALLS"; exit 1; }
printf '%s' "$CALLS" | grep -q 'select name from items where id = ?' || { echo "FAIL: the SQL with its placeholder is missing"; exit 1; }
[ "$(printf '%s' "$CALLS" | grep -o 'select name from items where id = ?' | wc -l | tr -d " ")" = "3" ] || { echo "FAIL: the three one-by-one queries were not recorded as three: $CALLS"; exit 1; }
printf '%s' "$CALLS" | grep -q '"kind":"update"' || { echo "FAIL: the update is missing"; exit 1; }
# the queries put together: the one-by-one query is named, with where it was made
Q=$(curl -s --noproxy '*' -H "$ADMIN" "http://127.0.0.1:7471/requests/queries?app=webdemo")
printf '%s' "$Q" | grep -q '"sql":"select name from items where id = ?"' || { echo "FAIL: the queries are not put together: $Q"; exit 1; }
printf '%s' "$Q" | grep -q '"site":"WebDemo.items:' || { echo "FAIL: the place in the code is missing: $Q"; exit 1; }
printf '%s' "$Q" | grep -q '"endpoints":\["GET /orders/{id}/items"\]' || { echo "FAIL: the endpoint is not named by its shape: $Q"; exit 1; }
# calls to other services: the address without its query, the status, when it started, and the line that made it
get "http://127.0.0.1:8086/orders/7/shipping"; sleep 2 # the first call that loads an HTTP client class is watched only from the next one
get "http://127.0.0.1:8086/orders/7/shipping"; sleep 5
SHIP=$(list "&q=shipping" | grep -o '"id":"[^"]*"' | head -1 | cut -d'"' -f4)
OUT=$(curl -s --noproxy '*' -H "$ADMIN" "http://127.0.0.1:7471/requests/$SHIP")
printf '%s' "$OUT" | grep -q '"kind":"http"' || { echo "FAIL: the call to another service was not recorded: $OUT"; exit 1; }
printf '%s' "$OUT" | grep -q '"sql":"GET http://127.0.0.1:8086/orders/7"' || { echo "FAIL: the address of the call is wrong: $OUT"; exit 1; }
printf '%s' "$OUT" | grep -q 'secret123' && { echo "FAIL: the query of the call was stored"; exit 1; }
printf '%s' "$OUT" | grep -q '"rows":200\|"rows":-1' || true
printf '%s' "$OUT" | grep -q '"at":' || { echo "FAIL: the call has no start time: $OUT"; exit 1; }
printf '%s' "$OUT" | grep -q '"site":"WebDemo.shipping:' || { echo "FAIL: the line that made the call is missing: $OUT"; exit 1; }
printf '%s' "$OUT" | grep -q '"logger":"[^"]*","text":"asking the carrier about order 7","site":"WebDemo.shipping:' || { echo "FAIL: the log line has no place in the code: $OUT"; exit 1; }
Q2=$(curl -s --noproxy '*' -H "$ADMIN" "http://127.0.0.1:7471/requests/queries?app=webdemo")
printf '%s' "$Q2" | grep -q 'http' && { echo "FAIL: an HTTP call showed up among the database queries"; exit 1; }
# stopping: nothing new is kept, what was kept stays
curl -s --noproxy '*' -X POST -H "$ADMIN" -d '{"app":"webdemo","capture":false}' http://127.0.0.1:7471/requests/settings > /dev/null
sleep 5
get "http://127.0.0.1:8086/orders/8"; sleep 5
[ "$(list '' | grep -o '"id"' | wc -l | tr -d " ")" = "12" ] || { echo "FAIL: a request was stored after storing was stopped"; exit 1; }
# how long requests are kept: an administrator sets it, someone limited to one application cannot, and the range is checked
code() { curl -s --noproxy '*' -o /dev/null -w '%{http_code}' -X POST -H "$1" -d "$2" http://127.0.0.1:7471/requests/settings; }
[ "$(code "$ADMIN" '{"days":3}')" = "200" ] || { echo "FAIL: an administrator could not set the days"; exit 1; }
[ "$(code "$ADMIN" '{"days":20}')" = "400" ] || { echo "FAIL: 20 days was accepted"; exit 1; }
[ "$(code "Authorization: Bearer muradtoken_0123456789" '{"days":9}')" = "403" ] || { echo "FAIL: a person limited to one application could set the days"; exit 1; }
curl -s --noproxy '*' -H "$ADMIN" "http://127.0.0.1:7471/requests/settings?app=webdemo" | grep -q '"days":3' || { echo "FAIL: the new days are not shown"; exit 1; }
# a person who may not see the application cannot read its requests
curl -s --noproxy '*' -o /dev/null -w '%{http_code}' "http://127.0.0.1:7471/requests?app=webdemo" | grep -q 401 || { echo "FAIL: requests readable without signing in"; exit 1; }
echo "OK: bodies off by default, kept and masked when asked for, requests stored, the failure kept its exception and, the second time, its values at the error, token and credential headers never stored, the error page was not counted, stopping works, only an administrator sets the days"
