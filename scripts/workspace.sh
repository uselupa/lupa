#!/usr/bin/env bash
# Clones the other Lupa repositories next to this one (or into LUPA_WORKSPACE), or updates them if
# they are already there. Run it once; the other scripts expect the repositories at ../lupa-*.
set -euo pipefail
cd "$(dirname "$0")/.."
W="${LUPA_WORKSPACE:-$(cd .. && pwd)}"
for repo in lupa-protocol lupa-agent-java lupa-server lupa-web lupa-spring-boot-starter lupa-agent-python lupa-intellij-plugin lupa-examples; do
  if [ -d "$W/$repo/.git" ]; then
    git -C "$W/$repo" pull --ff-only
  else
    git clone "https://github.com/uselupa/$repo.git" "$W/$repo"
  fi
done
echo "workspace ready in $W"
