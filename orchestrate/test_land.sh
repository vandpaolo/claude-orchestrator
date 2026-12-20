#!/usr/bin/env bash
# Tests for land.sh against a throwaway vault. Run in WSL: bash test_land.sh
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
pass=0; fail=0
ok()  { echo "PASS $1"; pass=$((pass+1)); }
bad() { echo "FAIL $1"; fail=$((fail+1)); }
check() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (expected $3, got $2)"; fi; }

V=$(mktemp -d /tmp/orchvault-XXXX); mkdir -p "$V/Runs" "$V/Sources"
git -C "$V" init -q -b main; git -C "$V" config user.name t; git -C "$V" config user.email t@t
touch "$V/Runs/.gitkeep"; git -C "$V" add -A; git -C "$V" commit -qm init
export ORCH_AGENT_VAULT="$V"

P=$(mktemp -d /tmp/orchland-XXXX); mkdir -p "$P/.orch"
export CLAUDE_PROJECT_DIR="$P"
newrun() { R="$P/runs/$1"; mkdir -p "$R/verdicts" "$R/shards/sources"; echo "$R" > "$P/.orch/active"; }
land() { bash "$HERE/land.sh" >/tmp/orchland-out 2>&1; echo $?; }
commits() { git -C "$V" rev-list --count HEAD; }

newrun 2026-12-20-a
check "no digest refused" "$(land)" 2
echo "# Answer" > "$R/digest.md"
check "no verdict refused" "$(land)" 2
printf '| shard | verdict |\n|---|---|\n| s1 | PASS |\n| s2 | PASS |\n' > "$R/verdicts/w1.md"
printf -- '---\ntype: source\n---\n# A\n' > "$R/shards/sources/vaswani2017-attention.md"
printf 'x\n' > "$R/shards/sources/bad name.md"
before=$(commits)
check "land ok" "$(land)" 0
check "exactly one commit" "$(( $(commits) - before ))" 1
grep -q '^status: verified$' "$V/Runs/2026-12-20-a.md" && ok "all PASS lands verified" || bad "all PASS lands verified"
grep -q '# Answer' "$V/Runs/2026-12-20-a.md" && ok "digest body copied" || bad "digest body copied"
[ -f "$V/Sources/vaswani2017-attention.md" ] && ok "source note copied" || bad "source note copied"
[ ! -e "$V/Sources/bad name.md" ] && ok "badly named source skipped" || bad "badly named source skipped"
check "landing twice refused" "$(land)" 2

newrun 2026-12-20-b
echo "# B" > "$R/digest.md"
printf '| s1 | PASS |\n| s2 | WARN |\n' > "$R/verdicts/w1.md"
printf 'NEW\n' > "$R/shards/sources/vaswani2017-attention.md"
check "land with WARN ok" "$(land)" 0
grep -q '^status: unverified$' "$V/Runs/2026-12-20-b.md" && ok "WARN lands unverified" || bad "WARN lands unverified"
grep -q NEW "$V/Sources/vaswani2017-attention.md" && bad "existing source not overwritten" || ok "existing source not overwritten"
[ -z "$(git -C "$V" status --porcelain)" ] && ok "vault clean after land" || bad "vault clean after land"

rm -rf "$V" "$P" /tmp/orchland-out
echo "---- $pass passed, $fail failed"
[ "$fail" = 0 ]
