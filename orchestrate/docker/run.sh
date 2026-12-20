#!/usr/bin/env bash
# Run experiment code in a throwaway container: no network, no root, read-only
# system, only the shard folder writable (/work) and the run's data/ read-only (/data).
# The only way orchestrate runs code.
# Usage: bash ~/.claude/skills/orchestrate/docker/run.sh [--gpu] <shard-dir> -- <cmd...>
# Exit: the command's own code; 2 = refused; 3 = GPU not set up.
set -euo pipefail
. "$(dirname "$(realpath "$0")")/lib.sh"
IMAGE=orch-py:cpu
TIMEOUT_S=1800

gpu=0
if [ "${1:-}" = "--gpu" ]; then gpu=1; shift; fi
[ $# -ge 3 ] && [ "$2" = "--" ] || die 2 "usage: run.sh [--gpu] <shard-dir> -- <cmd...>"
shard_arg=$1; shift 2
resolve_run

# Shard: resolve symlinks and .., then it must be strictly inside <run>/code/.
shard=$(realpath -e "$shard_arg" 2>/dev/null) || die 2 "shard folder not found: $shard_arg"
[ -d "$shard" ] || die 2 "not a folder: $shard"
case "$shard" in "$run/code/"?*) ;; *) die 2 "shard must be inside $run/code/" ;; esac
[[ "$shard" =~ ^[A-Za-z0-9._/-]+$ ]] || die 2 "shard path may only use letters, digits and . _ - /"

gpu_args=()
if [ "$gpu" = 1 ]; then
  docker info --format '{{json .Runtimes}}' 2>/dev/null | grep -q nvidia || die 3 "GPU not set up (no NVIDIA container toolkit)"
  IMAGE=orch-py:gpu; gpu_args=(--gpus all)
fi

mkdir -p "$run/logs" "$run/data"
log="$run/logs/$(basename "$shard")-$(date -u +%Y%m%dT%H%M%SZ).log"
echo "# $(date -u +%FT%TZ) shard=$shard image=$IMAGE cmd=$*" > "$log"

docker run "${BASE_ARGS[@]}" --network none \
  --tmpfs /tmp:rw,size=2g --pids-limit 512 --memory 8g --cpus 8 \
  "${gpu_args[@]}" \
  -v "$shard:/work" -v "$run/data:/data:ro" -w /work \
  "$IMAGE" timeout "$TIMEOUT_S" "$@" 2>&1 | tee -a "$log"
