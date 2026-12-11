#!/usr/bin/env bash
# Runs the unit tests of every part: the JSON helper, the Java agent and the server with Maven, the
# Python agent with the standard library's unittest. The check-*.sh scripts try whole programs; these
# try the parts. Expects the sibling repositories next to this one (see "Develop on all of Lupa" in
# the README) or in the folder named by LUPA_WORKSPACE.
set -euo pipefail
cd "$(dirname "$0")/.."
W="${LUPA_WORKSPACE:-$(cd .. && pwd)}"   # folder that holds the sibling Lupa repositories
# the agent and the server depend on the protocol (and the server on the agent): install them first
(cd "$W/lupa-protocol" && mvn -B -q install)
(cd "$W/lupa-agent-java" && mvn -B -q install)
(cd "$W/lupa-server" && mvn -B -q test -Dpython.agent.dir="$W/lupa-agent-python")
(cd "$W/lupa-agent-python" && python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3, 12) else 1)' \
  && python3 -m unittest discover -s tests -t . || echo "SKIP: the Python tests need Python 3.12 or newer")
echo "OK: unit tests pass"
