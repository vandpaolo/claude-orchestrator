# Shared by run.sh and fetch.sh. Source it; it sets $project and $run or exits 2.
# Both wrappers run outside the Claude sandbox, so nothing from the project is trusted.
die() { echo "$(basename "$0"): $2" >&2; exit "$1"; }

resolve_run() {
  project=${CLAUDE_PROJECT_DIR:-}
  if [ -z "$project" ] || [ ! -d "$project/.orch" ]; then
    project=""; local d; d=$(pwd -P)
    while [ "$d" != "/" ]; do
      if [ -d "$d/.orch" ]; then project=$d; break; fi
      d=$(dirname "$d")
    done
  fi
  [ -n "$project" ] || die 2 "not inside an orchestrate project"
  project=$(realpath -e "$project")
  # The marker sits in the writable project, so it must resolve to runs/<id>.
  local marker; marker=$(cat "$project/.orch/active" 2>/dev/null || true)
  [ -n "$marker" ] || die 2 "no active run"
  run=$(realpath -e "$marker" 2>/dev/null) || die 2 "active run does not exist"
  [ -d "$run" ] && [ "$(dirname "$run")" = "$project/runs" ] || die 2 "active run is not a folder under $project/runs"
}

# Hardened flags for every container both wrappers start.
BASE_ARGS=(--rm --init --user "$(id -u):$(id -g)" --cap-drop ALL
           --security-opt no-new-privileges --read-only)
