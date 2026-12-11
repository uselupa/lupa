#!/usr/bin/env bash
# Tries the Spring Boot starter's core (everything except the Spring glue) against a real server.
# Run scripts/build.sh first.
set -euo pipefail
cd "$(dirname "$0")/.."
W="${LUPA_WORKSPACE:-$(cd .. && pwd)}"   # folder that holds the sibling Lupa repositories
KEY=starterkey_0123456789
OUT=build/starter-check
rm -rf "$OUT" && mkdir -p "$OUT/classes"
javac --release 17 -g -cp build/demo -d "$OUT/classes" $W/lupa-spring-boot-starter/src/main/java/dev/lupa/spring/LupaBootstrap.java \
  $W/lupa-spring-boot-starter/src/check/java/check/StarterCheck.java
java -jar build/lupa-server.jar --port 7411 --data "$OUT/data" --agent-key "$KEY" --user admin:admintoken_0123456789 > "$OUT/server.log" 2>&1 &
SERVER=$!
PIDS="$SERVER"
trap 'kill $PIDS 2>/dev/null || true' EXIT
sleep 1.5
CP="$OUT/classes:build/demo"
# 1. started with -javaagent and no options: the starter hands over the server address
java -javaagent:build/lupa-agent.jar=port=7091,stderr=off -Dcheck.key="$KEY" -cp "$CP" check.StarterCheck http://127.0.0.1:7411 > "$OUT/one.log" 2>&1 &
PIDS="$PIDS $!"
# 2. started without the agent: the starter loads it into the running JVM (needs a JDK)
java -Dcheck.key="$KEY" -cp "$CP" check.StarterCheck http://127.0.0.1:7411 "$PWD/build/lupa-agent.jar" > "$OUT/two.log" 2>&1 &
PIDS="$PIDS $!"
# 3. no agent and no jar: a clear sentence, and the application runs on
java -cp "$CP" check.StarterCheck http://127.0.0.1:7411 > "$OUT/three.log" 2>&1 &
PIDS="$PIDS $!"
# 4. no agent and no path, but the agent travels inside the starter: it is loaded from there
mkdir -p "$OUT/bundle/META-INF/lupa" && cp build/lupa-agent.jar "$OUT/bundle/META-INF/lupa/lupa-agent.jar"
java -Dcheck.key="$KEY" -cp "$OUT/bundle:$CP" check.StarterCheck http://127.0.0.1:7411 > "$OUT/four.log" 2>&1 &
PIDS="$PIDS $!"
sleep 7
grep -h '^STARTER' "$OUT/one.log" "$OUT/two.log" "$OUT/three.log" "$OUT/four.log"
APPS=$(curl -s --noproxy '*' -H "Authorization: Bearer admintoken_0123456789" http://127.0.0.1:7411/apps)
ONLINE=$(printf '%s' "$APPS" | grep -o '"online":true' | wc -l)
grep -q 'STARTER Lupa: connecting' "$OUT/one.log" || { echo "FAIL: -javaagent case did not connect"; exit 1; }
grep -q 'STARTER Lupa: connecting' "$OUT/two.log" || { echo "FAIL: self-load case did not connect"; exit 1; }
grep -q 'STARTER Lupa is off: start the application with -javaagent' "$OUT/three.log" || { echo "FAIL: no clear message without an agent"; exit 1; }
grep -q 'order' "$OUT/three.log" || { echo "FAIL: the application did not keep running without the agent"; exit 1; }
grep -q 'STARTER Lupa: connecting' "$OUT/four.log" || { echo "FAIL: the agent inside the starter was not loaded"; exit 1; }
[ "$ONLINE" = "3" ] || { echo "FAIL: expected 3 instances on the server, saw $ONLINE: $APPS"; exit 1; }
echo "OK: the starter connected an agent started with -javaagent, loaded one from a path, loaded the one it carries, and stayed out of the way without one"
