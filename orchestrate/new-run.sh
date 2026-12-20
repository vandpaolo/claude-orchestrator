#!/usr/bin/env bash
# Start a run from the project root. Usage: bash new-run.sh <slug>
set -eu
here="$(cd "$(dirname "$0")" && pwd)"; slug="${1:?usage: new-run.sh <slug>}"
[ -d .orch ] || { echo "not an orchestrate project (no .orch/). Run init.sh first."; exit 1; }
run="$PWD/runs/$(date +%F)-$slug"
[ -e "$run" ] && { echo "exists: $run"; exit 1; }
mkdir -p "$run/shards" "$run/code" "$run/verdicts"
cp "$here"/template/* "$run/"
echo "- **AGENT vault**: ${ORCH_AGENT_VAULT:-not set}" >> "$run/brief.md"
echo "$run" > .orch/active
echo "active run: $run"
