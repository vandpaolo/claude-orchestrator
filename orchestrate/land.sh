#!/usr/bin/env bash
# Land the active run in the AGENT vault, as one git commit:
#   digest.md          -> Runs/<run-id>.md (status verified only if every verdict row is PASS)
#   shards/sources/*.md -> Sources/ (new names only; existing notes are never overwritten)
# The only way anything from a run reaches the vault. Run by the manager after the final verdict.
# Usage: bash ~/.claude/skills/orchestrate/land.sh
# Exit: 0 landed; 2 refused.
set -euo pipefail
. "$(dirname "$(realpath "$0")")/docker/lib.sh"
VAULT=${ORCH_AGENT_VAULT:-}
[ -n "$VAULT" ] || die 2 "ORCH_AGENT_VAULT is not set (path to the AGENT vault git repo)"

[ $# -eq 0 ] || die 2 "usage: land.sh (no arguments)"
resolve_run
id=$(basename "$run")
[ -s "$run/digest.md" ] || die 2 "no digest.md in the run"
verdicts=$(cat "$run"/verdicts/*.md 2>/dev/null) || die 2 "no verdict files in the run"
[ -d "$VAULT/.git" ] || die 2 "AGENT vault not found or not a git repo: $VAULT"
note="$VAULT/Runs/$id.md"
[ ! -e "$note" ] || die 2 "already landed: Runs/$id.md"

# Verdict rows are table lines; count the verdict words in them.
rows=$(grep '^|' <<<"$verdicts" || true)
count() { { grep -oE "\\b$1\\b" <<<"$rows" || true; } | wc -l; }
pass=$(count PASS); other=$(( $(count WARN) + $(count FAIL) + $(count BLOCKED) + $(count ERROR) ))
status=unverified
if [ "$pass" -gt 0 ] && [ "$other" = 0 ]; then status=verified; fi

mkdir -p "$VAULT/Runs" "$VAULT/Sources"
{
  printf -- '---\ntype: run\nstatus: %s\nrun: %s\nverdict: "PASS %s, other %s"\nby: orchestrate\ncreated: %s\n---\n' \
    "$status" "$id" "$pass" "$other" "$(date +%F)"
  cat "$run/digest.md"
} > "$note"
added=("Runs/$id.md")

for f in "$run"/shards/sources/*.md; do
  [ -f "$f" ] || continue
  name=$(basename "$f")
  if [[ ! "$name" =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,99}\.md$ ]]; then echo "skipped (name): $name" >&2; continue; fi
  if [ -e "$VAULT/Sources/$name" ]; then echo "skipped (exists): Sources/$name" >&2; continue; fi
  cp "$f" "$VAULT/Sources/$name"; added+=("Sources/$name")
done

git -C "$VAULT" add -- "${added[@]}"
git -C "$VAULT" commit -q -m "run: land $id" -- "${added[@]}"
echo "landed $id as $status ($((${#added[@]} - 1)) source notes): $(git -C "$VAULT" rev-parse --short HEAD)"
