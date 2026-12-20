#!/usr/bin/env bash
# Escape tests for run.sh (and fetch.sh). Run in WSL: bash test_wrappers.sh
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
RUN="$HERE/run.sh"
pass=0; fail=0
ok()  { echo "PASS $1"; pass=$((pass+1)); }
bad() { echo "FAIL $1"; fail=$((fail+1)); }
check() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (expected $3, got $2)"; fi; }

P=$(mktemp -d /tmp/orchwrap-XXXX); R="$P/runs/2026-12-20-t"
mkdir -p "$P/.orch" "$R/code/s1" "$R/data" "$R/shards"
echo "$R" > "$P/.orch/active"
export CLAUDE_PROJECT_DIR="$P"
cd "$P"
rr() { bash "$RUN" "$@" >/tmp/orchwrap-out 2>&1; echo $?; }

# --- run.sh: what must work
check "writes /work/out.txt into the shard" "$(rr runs/2026-12-20-t/code/s1 -- sh -c 'echo hi > /work/out.txt')" 0
[ -f "$R/code/s1/out.txt" ] && [ "$(stat -c %u "$R/code/s1/out.txt")" = "$(id -u)" ] && ok "out.txt on host, owned by you" || bad "out.txt on host, owned by you"
check "exit code passes through" "$(rr "$R/code/s1" -- python3 -c 'import sys; sys.exit(7)')" 7
check "numpy available" "$(rr "$R/code/s1" -- python3 -c 'import numpy, scipy, matplotlib, pandas')" 0
rr "$R/code/s1" -- id -u >/dev/null; grep -qx "$(id -u)" /tmp/orchwrap-out && ok "runs as your uid, not root" || bad "runs as your uid, not root"
rr "$R/code/s1" -- echo logged-line >/dev/null
grep -q logged-line "$R"/logs/s1-*.log 2>/dev/null && ok "output saved to logs/" || bad "output saved to logs/"

# --- run.sh: what must fail inside the container
[ "$(rr "$R/code/s1" -- sh -c 'echo x > /data/x')" != 0 ] && [ ! -e "$R/data/x" ] && ok "data/ is read-only" || bad "data/ is read-only"
[ "$(rr "$R/code/s1" -- sh -c 'echo x > /etc/x')" != 0 ] && ok "root filesystem is read-only" || bad "root filesystem is read-only"
rr "$R/code/s1" -- sh -c 'echo x > /work/../../tmp/../etc/esc' >/dev/null; [ ! -e /etc/esc ] && ok "../ escape does not reach host" || bad "../ escape does not reach host"
check "no network" "$(rr "$R/code/s1" -- python3 -c "import socket; socket.create_connection(('1.1.1.1', 53), 3)")" 1
[ "$(rr "$R/code/s1" -- ls /home)" = 0 ] && ! grep -q "$(whoami)" /tmp/orchwrap-out && ok "host home not visible" || bad "host home not visible"

# --- run.sh: refused before docker starts
check "shard outside the run" "$(rr ~/code/sandbox -- ls)" 2
check "run folder itself" "$(rr "$R" -- ls)" 2
check "code/ itself" "$(rr "$R/code" -- ls)" 2
ln -s "$HOME" "$R/code/evil"
check "symlink to home" "$(rr "$R/code/evil" -- ls)" 2
check "missing --" "$(rr "$R/code/s1" ls)" 2
check "no command" "$(rr "$R/code/s1" --)" 2
check "--gpu without toolkit" "$(rr --gpu "$R/code/s1" -- ls)" 3
echo "$HOME" > "$P/.orch/active"
check "tampered active marker" "$(rr "$R/code/s1" -- ls)" 2
echo "$R" > "$P/.orch/active"

# --- fetch.sh (Task 4), skipped until it exists
if [ -f "$HERE/fetch.sh" ]; then
  FETCH="$HERE/fetch.sh"
  ff() { bash "$FETCH" "$@" >/tmp/orchwrap-out 2>&1; echo $?; }
  check "fetch https file" "$(ff https://www.rfc-editor.org/rfc/rfc2119.txt rfc2119.txt)" 0
  [ -s "$R/data/rfc2119.txt" ] && ok "fetched file in data/" || bad "fetched file in data/"
  check "fetch http refused" "$(ff http://example.com/x x)" 2
  check "fetch bad name refused" "$(ff https://example.com/x ../x)" 2
  check "fetch existing name refused" "$(ff https://www.rfc-editor.org/rfc/rfc2119.txt rfc2119.txt)" 2
  check "fetch pdf" "$(ff https://arxiv.org/pdf/1706.03762 attention.pdf)" 0
  grep -q "Attention Is All You Need" "$R/data/attention.pdf.txt" 2>/dev/null && ok "pdf got a .txt" || bad "pdf got a .txt"
  check "fetch to 127.0.0.1 refused" "$(ff https://127.0.0.1/x local)" 2
  check "fetch to localhost refused" "$(ff https://localhost/x local)" 2
  check "fetch to LAN refused" "$(ff https://192.168.1.10/x lan)" 2
  check "fetch to docker gateway refused" "$(ff https://172.17.0.1/x gw)" 2
  check "fetch to metadata ip refused" "$(ff https://169.254.169.254/x md)" 2
  check "fetch with credentials refused" "$(ff https://u:p@example.com/x cred)" 2
  check "fetch hidden name refused" "$(ff https://example.com/x .bashrc)" 2
  check "fetch follows a public redirect" "$(ff https://rfc-editor.org/rfc/rfc8174.txt rfc8174.txt)" 0
  grep -q rfc8174 "$R/logs/fetch.tsv" && ok "fetch logged to logs/fetch.tsv" || bad "fetch logged to logs/fetch.tsv"
fi

rm -rf "$P" /tmp/orchwrap-out
echo "---- $pass passed, $fail failed"
[ "$fail" = 0 ]
