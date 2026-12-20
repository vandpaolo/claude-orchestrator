#!/usr/bin/env bash
# Set up a project for /orchestrate (once). Usage: bash init.sh [project-dir]
set -eu
here="$(dirname "$(realpath "$0")")"; p="$(cd "${1:-.}" && pwd)"
mkdir -p "$p/runs" "$p/.orch" "$p/.claude"
if [ -e "$p/.claude/settings.json" ]; then
  echo "exists: $p/.claude/settings.json (not touched). Merge by hand from $here/project/settings.json"
else
  sed "s|{skill}|$here|" "$here/project/settings.json" > "$p/.claude/settings.json"; echo "wrote .claude/settings.json"
fi
touch "$p/.gitignore"
for line in ".orch/" "runs/*/code/"; do grep -qxF "$line" "$p/.gitignore" || echo "$line" >> "$p/.gitignore"; done
echo "ready: $p"
