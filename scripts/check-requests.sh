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
[ "$(printf '%s' "$ALL" | grep -o '"id"' | wc -l)" = "4" ] || { echo "FAIL: expected 4 requests (the container's own error page must not count): $ALL"; exit 1; }
printf '%s' "$(list '&status=error')" | grep -q 'unknown coupon' || { echo "FAIL: the failed request is missing its exception"; exit 1; }
ID=$(list "&status=ok" | grep -o '"id":"[^"]*"' | head -1 | cut -d'"' -f4)
ONE=$(curl -s --noproxy '*' -H "$ADMIN" "http://127.0.0.1:7471/requests/$ID")
printf '%s' "$ONE" | grep -q 'hunter2' && { echo "FAIL: a token value was stored"; exit 1; }
printf '%s' "$ONE" | grep -q 'token=\*\*\*' || { echo "FAIL: the token was not masked: $ONE"; exit 1; }
printf '%s' "$ONE" | grep -qi 'secret\|session=abc\|"authorization"\|"cookie"' && { echo "FAIL: a credential header was stored: $ONE"; exit 1; }
# stopping: nothing new is kept, what was kept stays
curl -s --noproxy '*' -X POST -H "$ADMIN" -d '{"app":"webdemo","capture":false}' http://127.0.0.1:7471/requests/settings > /dev/null
sleep 5
get "http://127.0.0.1:8086/orders/8"; sleep 5
[ "$(list '' | grep -o '"id"' | wc -l)" = "4" ] || { echo "FAIL: a request was stored after storing was stopped"; exit 1; }
# how long requests are kept: an administrator sets it, someone limited to one application cannot, and the range is checked
code() { curl -s --noproxy '*' -o /dev/null -w '%{http_code}' -X POST -H "$1" -d "$2" http://127.0.0.1:7471/requests/settings; }
[ "$(code "$ADMIN" '{"days":3}')" = "200" ] || { echo "FAIL: an administrator could not set the days"; exit 1; }
[ "$(code "$ADMIN" '{"days":20}')" = "400" ] || { echo "FAIL: 20 days was accepted"; exit 1; }
[ "$(code "Authorization: Bearer muradtoken_0123456789" '{"days":9}')" = "403" ] || { echo "FAIL: a person limited to one application could set the days"; exit 1; }
curl -s --noproxy '*' -H "$ADMIN" "http://127.0.0.1:7471/requests/settings?app=webdemo" | grep -q '"days":3' || { echo "FAIL: the new days are not shown"; exit 1; }
# a person who may not see the application cannot read its requests
curl -s --noproxy '*' -o /dev/null -w '%{http_code}' "http://127.0.0.1:7471/requests?app=webdemo" | grep -q 401 || { echo "FAIL: requests readable without signing in"; exit 1; }
echo "OK: 4 requests stored, the failure kept its exception, token and credential headers never stored, the error page was not counted, stopping works, only an administrator sets the days"
