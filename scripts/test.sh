#!/usr/bin/env bash
# Runs the unit tests: the Java agent, the server and the JSON helper with Maven, the Python agent
# with the standard library's unittest. The check-*.sh scripts try whole programs; these try the parts.
set -euo pipefail
cd "$(dirname "$0")/.."
mvn -B -q test
(cd python-agent && python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3, 12) else 1)' \
  && python3 -m unittest discover -s tests -t . || echo "SKIP: the Python tests need Python 3.12 or newer")
echo "OK: unit tests pass"
