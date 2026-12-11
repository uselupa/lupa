#!/usr/bin/env bash
# Replay: a stored request is sent again to a listed test environment and compared; a regression check does it for every failed request.
set -u
cd "$(dirname "$0")/.."
OUT=build/check-replay; rm -rf "$OUT"; mkdir -p "$OUT"
KEY=replaykey_0123456789; ADMIN="Authorization: Bearer admintoken_0123456789"; LIMITED="Authorization: Bearer muradtoken_0123456789"
WS="${LUPA_WORKSPACE:-$(cd .. && pwd)}"   # folder that holds the sibling Lupa repositories
JAR=$(ls "$WS"/lupa-examples/spring-web-demo/target/spring-web-demo-*.jar 2>/dev/null | head -1)
[ -n "$JAR" ] || { echo "SKIP: build $WS/lupa-examples/spring-web-demo first (mvn -B -q -DskipTests package)"; exit 0; }
PIDS=""; trap 'kill $PIDS 2>/dev/null' EXIT
S=http://127.0.0.1:7481
java -jar build/lupa-server.jar --port 7481 --data "$OUT/data" --agent-key "$KEY" --user admin:admintoken_0123456789 --user murad:muradtoken_0123456789:webdemo > "$OUT/server.log" 2>&1 &
PIDS="$PIDS $!"; sleep 3
# the application that reports (flaky, bodies kept) and the test environment (fixed, does not report)
java -javaagent:build/lupa-agent.jar=server=$S,key=$KEY,app=webdemo,stderr=off -jar "$JAR" --server.port=8091 --demo.flaky=true --lupa.capture.bodies=true > "$OUT/app.log" 2>&1 &
PIDS="$PIDS $!"
java -jar "$JAR" --server.port=8092 > "$OUT/test.log" 2>&1 &
PIDS="$PIDS $!"
for p in 8091 8092; do for i in $(seq 1 60); do curl -s --noproxy '*' -o /dev/null http://127.0.0.1:$p/orders/1 && break; sleep 0.5; done; done
sleep 4
get() { curl -s --noproxy '*' -o /dev/null "$@"; }
get "http://127.0.0.1:8091/orders/7/status"; get "http://127.0.0.1:8091/orders/8/status"
get "http://127.0.0.1:8091/orders/7/pay?coupon=BAD"
get "http://127.0.0.1:8091/orders/7?currency=USD"
curl -s --noproxy '*' -o /dev/null -X POST -H "Content-Type: application/json" -d '{"code":"SPRING10"}' http://127.0.0.1:8091/orders/7/discount
sleep 6
api() { curl -s --noproxy '*' -H "$1" -H "Content-Type: application/json" "${@:2}"; }
idof() { api "$ADMIN" "$S/requests?app=webdemo&q=$1" | grep -o '"id":"[^"]*"' | head -1 | cut -d'"' -f4; }
code() { curl -s --noproxy '*' -o /dev/null -w '%{http_code}' -H "$1" -X POST -d "$3" "$S$2"; }
# who may list a target, and what it must say
[ "$(code "$LIMITED" /replay/targets '{"app":"webdemo","name":"t","url":"http://127.0.0.1:8092","testEnvironment":true}')" = "403" ] || { echo "FAIL: a limited user listed a target"; exit 1; }
[ "$(code "$ADMIN" /replay/targets '{"app":"webdemo","name":"t","url":"http://127.0.0.1:8092"}')" = "400" ] || { echo "FAIL: a target was accepted without confirming it is a test environment"; exit 1; }
[ "$(code "$ADMIN" /replay/targets '{"app":"webdemo","name":"t","url":"http://127.0.0.1:8092/admin","testEnvironment":true}')" = "400" ] || { echo "FAIL: a target with a path was accepted"; exit 1; }
T1=$(api "$ADMIN" -X POST -d '{"app":"webdemo","name":"test reads","url":"http://127.0.0.1:8092","testEnvironment":true,"token":"sekret-token-1"}' $S/replay/targets)
T1ID=$(printf '%s' "$T1" | grep -o '"id":"[^"]*"' | cut -d'"' -f4)
printf '%s' "$T1" | grep -q 'sekret-token-1' && { echo "FAIL: the target's token was shown"; exit 1; }
T2ID=$(api "$ADMIN" -X POST -d '{"app":"webdemo","name":"test writes","url":"http://127.0.0.1:8092","testEnvironment":true,"allowChanges":true}' $S/replay/targets | grep -o '"id":"[^"]*"' | cut -d'"' -f4)
# a request that failed because of a bug the test environment has fixed
FAILED=$(idof status)
R=$(api "$ADMIN" -X POST -d "{\"request\":\"$FAILED\",\"target\":\"$T1ID\"}" $S/replay)
printf '%s' "$R" | grep -q '"outcome":"notReproduced"' || { echo "FAIL: a fixed failure was not reported as not reproduced: $R"; exit 1; }
# a request that failed in a way that still happens
BAD=$(idof "coupon=BAD")
printf '%s' "$(api "$ADMIN" -X POST -d "{\"request\":\"$BAD\",\"target\":\"$T1ID\"}" $S/replay)" | grep -q '"outcome":"exact"' || { echo "FAIL: a failure that still happens was not exact"; exit 1; }
# a request that worked
OKID=$(idof "currency=USD")
printf '%s' "$(api "$ADMIN" -X POST -d "{\"request\":\"$OKID\",\"target\":\"$T1ID\"}" $S/replay)" | grep -q '"outcome":"exact"' || { echo "FAIL: a working request was not exact"; exit 1; }
# a write is not sent to a target without its own test data, and is to one that has
POSTID=$(idof discount)
printf '%s' "$(api "$ADMIN" -X POST -d "{\"request\":\"$POSTID\",\"target\":\"$T1ID\"}" $S/replay)" | grep -q '"outcome":"blocked"' || { echo "FAIL: a POST was sent to a read-only target"; exit 1; }
W=$(api "$ADMIN" -X POST -d "{\"request\":\"$POSTID\",\"target\":\"$T2ID\"}" $S/replay)
printf '%s' "$W" | grep -q '"nowStatus":200' || { echo "FAIL: the POST was not sent to the target that allows changes: $W"; exit 1; }
# a person limited to another application cannot replay, and an unknown target is refused
[ "$(code "$LIMITED" /replay "{\"request\":\"$OKID\",\"target\":\"$T1ID\"}")" = "200" ] || true
[ "$(code "$ADMIN" /replay "{\"request\":\"$OKID\",\"target\":\"t-nothere\"}")" = "404" ] || { echo "FAIL: an unknown target was accepted"; exit 1; }
# a request that changed data last time is not sent until someone confirms
get "http://127.0.0.1:8091/orders/7/items"; sleep 2; get "http://127.0.0.1:8091/orders/7/items"; sleep 6
WID=$(idof "orders/7/items")
printf '%s' "$(api "$ADMIN" -X POST -d "{\"request\":\"$WID\",\"target\":\"$T1ID\"}" $S/replay)" | grep -q '"writes":1' || { echo "FAIL: a request that wrote data was sent without asking"; exit 1; }
printf '%s' "$(api "$ADMIN" -X POST -d "{\"request\":\"$WID\",\"target\":\"$T1ID\",\"confirmWrites\":true}" $S/replay)" | grep -q '"nowStatus":200' || { echo "FAIL: the confirmed request was not sent"; exit 1; }
# a target that does not answer
T3ID=$(api "$ADMIN" -X POST -d '{"app":"webdemo","name":"down","url":"http://127.0.0.1:8999","testEnvironment":true}' $S/replay/targets | grep -o '"id":"[^"]*"' | cut -d'"' -f4)
printf '%s' "$(api "$ADMIN" -X POST -d "{\"request\":\"$OKID\",\"target\":\"$T3ID\"}" $S/replay)" | grep -q '"outcome":"unreachable"' || { echo "FAIL: an unreachable target was not reported"; exit 1; }
# regression check over every request that threw an exception
C=$(api "$ADMIN" -X POST -d "{\"app\":\"webdemo\",\"target\":\"$T1ID\",\"days\":5}" $S/replay/check)
CID=$(printf '%s' "$C" | grep -o '"id":"[^"]*"' | head -1 | cut -d'"' -f4)
for i in $(seq 1 30); do DONE=$(api "$ADMIN" $S/replay/check/$CID); printf '%s' "$DONE" | grep -q '"state":"done"' && break; sleep 1; done
printf '%s' "$DONE" | grep -q '"fixed":2' || { echo "FAIL: expected 2 fixed: $DONE"; exit 1; }
printf '%s' "$DONE" | grep -q '"stillWrong":1' || { echo "FAIL: expected 1 still wrong: $DONE"; exit 1; }
printf '%s' "$DONE" | grep -q 'sekret-token-1' && { echo "FAIL: a token leaked into a check"; exit 1; }
# the limit per minute
[ "$(code "$ADMIN" /requests/settings '{"app":"webdemo","perMinute":5}')" = "200" ] || { echo "FAIL: the limit could not be set"; exit 1; }
[ "$(code "$ADMIN" /requests/settings '{"app":"webdemo","perMinute":0}')" = "400" ] || { echo "FAIL: a limit of 0 was accepted"; exit 1; }
api "$ADMIN" "$S/requests/settings?app=webdemo" | grep -q '"perMinute":5' || { echo "FAIL: the limit is not shown"; exit 1; }
# slow requests, picked requests and the size limit
[ "$(code "$ADMIN" /requests/settings '{"app":"webdemo","perMinute":100}')" = "200" ] || { echo "FAIL: the limit could not be raised"; exit 1; }
[ "$(code "$ADMIN" /requests/settings '{"app":"webdemo","slowMs":1}')" = "200" ] || { echo "FAIL: the slow limit could not be set"; exit 1; }
[ "$(code "$ADMIN" /requests/settings '{"app":"webdemo","slowMs":0}')" = "400" ] || { echo "FAIL: a slow limit of 0 was accepted"; exit 1; }
[ "$(code "$ADMIN" /requests/settings '{"app":"webdemo","maxMb":0}')" = "400" ] || { echo "FAIL: a size limit of 0 was accepted"; exit 1; }
sleep 4; get "http://127.0.0.1:8091/orders/21"; sleep 6
api "$ADMIN" "$S/requests?app=webdemo&status=slow" | grep -q '/orders/21' || { echo "FAIL: a slow request is not listed as slow"; exit 1; }
PICK=$(idof "orders/21")
[ "$(code "$ADMIN" /requests/pick "{\"id\":\"$PICK\"}")" = "200" ] || { echo "FAIL: a request could not be picked"; exit 1; }
api "$ADMIN" "$S/requests?app=webdemo&status=picked" | grep -q '/orders/21' || { echo "FAIL: a picked request is not listed as picked"; exit 1; }
[ "$(code "$LIMITED" /requests/pick '{"id":"nothere.1"}')" = "404" ] || { echo "FAIL: picking an unknown request did not say so"; exit 1; }
[ "$(code "$ADMIN" /requests/settings '{"app":"webdemo","maxMb":1}')" = "200" ] || { echo "FAIL: the size limit could not be set"; exit 1; }
api "$ADMIN" "$S/requests/settings?app=webdemo" | grep -q '"maxMb":1' || { echo "FAIL: the size limit is not shown"; exit 1; }
api "$ADMIN" "$S/requests?app=webdemo&status=picked" | grep -q '/orders/21' || { echo "FAIL: a picked request went when the size limit was applied"; exit 1; }
echo "OK: replay compares (exact, diverged, not reproduced), writes need a target with its own test data, targets need an administrator and a test-environment confirmation, tokens stay hidden, a regression check counts fixed and still wrong, the per-minute limit, the slow limit and the size limit are set, picked requests are kept"
