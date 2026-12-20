#!/usr/bin/env bash
# End the active run (workers can no longer write). Usage: bash end-run.sh
set -eu
[ -f .orch/active ] || { echo "no active run"; exit 0; }
echo "ended: $(cat .orch/active)"; rm -f .orch/active
