#!/usr/bin/env bash
# Measures what Lupa costs on a hot path: one small method called 20 million times per round,
# in six set-ups. Takes about two minutes. Run scripts/build.sh first, on a quiet machine.
set -euo pipefail
cd "$(dirname "$0")/.."
W="${LUPA_WORKSPACE:-$(cd .. && pwd)}"   # folder that holds the sibling Lupa repositories
JAR=build/lupa-agent.jar
PORT=7391
LINE=$(grep -n 'long cents = Math.round' $W/lupa-examples/bench/src/bench/Bench.java | cut -d: -f1)
mkdir -p build/bench
javac --release 17 -g -d build/bench $W/lupa-examples/bench/src/bench/Bench.java

measure() { # name, java options, then the lupa commands to run once the program is ready
  local name=$1 options=$2; shift 2
  java $options -cp build/bench bench.Bench 5 > build/bench-run.log 2>&1 &
  local pid=$!
  while ! grep -q '^ready' build/bench-run.log; do sleep 0.2; done
  for command in "$@"; do
    java -jar $JAR $command --port $PORT > /dev/null
  done
  wait $pid
  printf '%-58s %s\n' "$name" "$(grep '^RESULT' build/bench-run.log | sed 's/RESULT //; s/  checksum.*//')"
}

AGENT="-javaagent:$JAR=port=$PORT,stderr=off"
measure "1. no agent"                                              ""
measure "2. agent loaded, nothing set"                             "$AGENT"
measure "3. exception watch on the class"                          "$AGENT" "watch bench.Bench"
measure "4. log point, condition never true"                       "$AGENT" "add bench.Bench:$LINE subtotal --when i<0 --max-hits 1000 --ttl 3600"
measure "5. log point, every call wants to report (10 a second do)" "$AGENT" "add bench.Bench:$LINE subtotal,discount --max-hits 1000 --ttl 3600"
measure "6. the same log point after it expired"                   "$AGENT" "add bench.Bench:$LINE subtotal --max-hits 1 --ttl 3600"
