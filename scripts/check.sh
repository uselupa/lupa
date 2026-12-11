#!/usr/bin/env bash
# Four checks, about two minutes. Run scripts/build.sh first.
# 1. Runs the edge-case program twice, once plain and once with every method watched and a log
#    point set, and compares what the two print. Instrumented code must behave exactly like the original.
# 2. Captures values in a program full of secrets and searches everything the agent produced for them.
# 3. Starts a server and two instances of the demo, and sends one request through the server to both.
# 4. Exercises conditions, value paths, collection contents, constructors and the "show only" mode.
set -euo pipefail
cd "$(dirname "$0")/.."
W="${LUPA_WORKSPACE:-$(cd .. && pwd)}"   # folder that holds the sibling Lupa repositories

ROUNDS=20
PORT=7373
JAR=build/lupa-agent.jar

java -cp build/edge edge.EdgeCases > build/check-plain.log 2>&1 &
plain=$!
java -javaagent:$JAR=port=$PORT -cp build/edge edge.EdgeCases > build/check-agent.log 2>&1 &
agent=$!
trap 'kill $plain $agent 2>/dev/null || true' EXIT

sleep 2
java -jar $JAR watch edge.EdgeCases --port $PORT --max-hits 1000 > /dev/null
java -jar $JAR add edge.EdgeCases:58 total --port $PORT > /dev/null
sleep $((ROUNDS + 3))

grep '^round' build/check-plain.log | head -n $ROUNDS > build/check-plain.txt
grep '^round' build/check-agent.log | head -n $ROUNDS > build/check-agent.txt
reports=$(grep -c '^\[lupa\] exception' build/check-agent.log || true)

if [ "$(wc -l < build/check-plain.txt)" -ne "$ROUNDS" ]; then
  echo "FAILED: the program did not reach $ROUNDS rounds"; exit 1
fi
if ! diff build/check-plain.txt build/check-agent.txt > /dev/null; then
  echo "FAILED: the instrumented program behaved differently"
  diff build/check-plain.txt build/check-agent.txt || true
  exit 1
fi
if grep -qiE 'could not instrument|rejected' build/check-agent.log; then
  echo "FAILED: the agent reported an instrumentation problem"; exit 1
fi
if [ "$reports" -lt 10 ]; then
  echo "FAILED: expected exception reports, saw $reports"; exit 1
fi
echo "OK: $ROUNDS rounds identical with and without the agent, $reports exceptions reported"

SECRET_PORT=7374
java -javaagent:$JAR=port=$SECRET_PORT,mask=iban:phone -cp build/edge edge.Secrets > build/check-secrets.log 2>&1 &
secrets=$!
trap 'kill $plain $agent $secrets 2>/dev/null || true' EXIT
sleep 2
java -jar $JAR watch edge.Secrets --port $SECRET_PORT > /dev/null
java -jar $JAR add edge.Secrets:47 --port $SECRET_PORT > /dev/null
java -jar $JAR add edge.Secrets:47 account.password,password,token,note,account.iban --port $SECRET_PORT > /dev/null
sleep 5
java -jar $JAR events --port $SECRET_PORT > build/check-secrets.events
captured=$(grep -c '^\[lupa\]' build/check-secrets.log || true)
if [ "$captured" -lt 5 ]; then
  echo "FAILED: expected captured values in the secrets program, saw $captured lines"; exit 1
fi
if cat build/check-secrets.log build/check-secrets.events | grep -qE 'hunter2|sk_live|4111|eyJhbG|AZ21|555 01 23|leak-test@|0505550199'; then
  echo "FAILED: a secret appeared in captured output"; exit 1
fi
echo "OK: $captured captured lines, no password, key, card number, token, e-mail, phone number or masked name leaked"

# 3. A server, two instances of one application, one request that must reach both.
SERVER_PORT=7375
TOKEN=check-token-0123456789
KEY=check-agent-key-0123456789
rm -rf build/check-server-data
READER=check-reader-0123456789
OTHER=check-other-0123456789
java -jar build/lupa-server.jar --port $SERVER_PORT --data build/check-server-data \
  --user checker:$TOKEN --user reader:$READER:*:read --user other:$OTHER:billing \
  --agent-key $KEY > build/check-server.log 2>&1 &
server=$!
trap 'kill $plain $agent $secrets $server $one $two 2>/dev/null || true' EXIT
one=; two=
sleep 2
link="server=http://127.0.0.1:$SERVER_PORT,app=orders,key=$KEY,stderr=off"
java -javaagent:$JAR=port=7376,token=check-local-token,$link -cp build/demo demo.DemoApp > build/check-one.log 2>&1 &
one=$!
java -javaagent:$JAR=port=7377,$link -cp build/demo demo.DemoApp > build/check-two.log 2>&1 &
two=$!
sleep 4
lupa="java -jar $JAR --server http://127.0.0.1:$SERVER_PORT --token $TOKEN"
if java -jar $JAR --server http://127.0.0.1:$SERVER_PORT --token wrong-token apps > /dev/null 2>&1; then
  echo "FAILED: the server accepted a wrong token"; exit 1
fi
server_as() { java -jar $JAR --server http://127.0.0.1:$SERVER_PORT --token "$@"; }
if server_as $READER add demo.OrderService:17 --app orders > /dev/null 2>&1; then
  echo "FAILED: a read-only user created a probe"; exit 1
fi
if server_as $OTHER add demo.OrderService:17 --app orders > /dev/null 2>&1; then
  echo "FAILED: a user created a probe in an application that is not theirs"; exit 1
fi
if server_as $OTHER events --app orders > /dev/null 2>&1; then
  echo "FAILED: a user read values of an application that is not theirs"; exit 1
fi
if java -jar $JAR list --port 7376 > /dev/null 2>&1; then
  echo "FAILED: the local endpoint answered without its token"; exit 1
fi
if ! curl -fsS --noproxy '*' http://127.0.0.1:$SERVER_PORT/ | grep -q '<title>Lupa</title>'; then
  echo "FAILED: the web screen is not served"; exit 1
fi
if ! curl -fsS --noproxy '*' -H "Authorization: Bearer $TOKEN" "http://127.0.0.1:$SERVER_PORT/classes?app=orders&q=coup" | grep -q 'demo.CouponService'; then
  echo "FAILED: the server does not suggest the application's class names"; exit 1
fi
$lupa add demo.OrderService:17 subtotal,discount --app orders > /dev/null
sleep 8
$lupa events --app orders > build/check-server.events
reporting=$(grep -o '"agent":"[^"]*"' build/check-server.events | sort -u | wc -l)
if [ "$reporting" -ne 2 ]; then
  echo "FAILED: expected events from 2 instances, saw $reporting"; exit 1
fi
$lupa rm p1 > /dev/null
sleep 5
left=$(java -jar $JAR list --port 7376 --token check-local-token | grep -c '"id"' || true)
if [ "$left" -ne 0 ]; then
  echo "FAILED: the probe was not removed from an instance"; exit 1
fi
if ! $lupa audit | grep -q '"action":"probe.delete"'; then
  echo "FAILED: the audit log has no record of the removal"; exit 1
fi
echo "OK: one request reached 2 instances through the server, was removed from both, and is in the audit log"
echo "OK: read-only and other-application users were refused, the local token is enforced, the web screen is served"

# 4. Conditions, value paths, collection contents, constructors and "show only".
LINE=$(grep -n 'return sum + size' $W/lupa-examples/edge-cases/src/edge/Features.java | cut -d: -f1)
java -javaagent:$JAR=port=7378 -cp build/edge edge.Features > build/check-features.log 2>&1 &
features=$!
java -javaagent:$JAR=port=7379,show=sum:round -cp build/edge edge.Features > build/check-shown.log 2>&1 &
shown=$!
trap 'kill $plain $agent $secrets $server $one $two $features $shown 2>/dev/null || true' EXIT
sleep 2
local_lupa() { java -jar $JAR "$@"; }
local_lupa add edge.Features:$LINE 'cart.items.size(),cart.items[0].price,cart.status.name(),lazy,cart.items' --port 7378 > /dev/null
local_lupa add edge.Features:$LINE round,sum --when 'cart.status == "PAID" && sum > 25' --port 7378 > /dev/null
local_lupa watch 'edge.Features$Cart' --port 7378 > /dev/null
local_lupa add edge.Features:$LINE --port 7379 > /dev/null
if local_lupa add edge.Features:$LINE 'cart.total()' --port 7378 > /dev/null 2>&1; then
  echo "FAILED: a method call that is not on the safe list was accepted"; exit 1
fi
sleep 11
log=build/check-features.log
for expected in 'cart.status.name()="' 'lazy=Lazy(not read)' 'cart.items=ArrayList(size=' 'Features$Cart.<init>:'; do
  if ! grep -qF "$expected" $log; then
    echo "FAILED: expected '$expected' in the captured output"; exit 1
  fi
done
if grep -E 'round=[0-9]+  sum=' $log | grep -qvE 'sum=(30|100)\.0'; then
  echo "FAILED: the condition let through a hit it should have left out"; exit 1
fi
if ! grep -qE 'round=[0-9]+  sum=(30|100)\.0' $log; then
  echo "FAILED: the conditional log point never fired"; exit 1
fi
if grep -hE '^round' $log build/check-shown.log | grep -qvE 'lazyTouched=0$'; then
  echo "FAILED: a collection Lupa does not know was read"; exit 1
fi
if ! grep -qF 'cart=***' build/check-shown.log || ! grep -qE 'sum=[0-9]' build/check-shown.log || grep -qF 'sku-' build/check-shown.log; then
  echo "FAILED: 'show only' did not hide everything outside its list"; exit 1
fi
echo "OK: conditions, paths, collections and constructors work; an unknown collection is never read; 'show only' hides the rest"
