#!/usr/bin/env python3
"""PostToolUse logger for /orchestrate: appends one JSON line per tool call
to <active run>/events.jsonl. Never blocks: any error just exits 0."""
import json, os, sys, time

try:
    data = json.load(sys.stdin)
    project = os.environ.get("CLAUDE_PROJECT_DIR") or data.get("cwd") or os.getcwd()
    marker = os.path.join(project, ".orch", "active")
    run = open(marker).read().strip() if os.path.isfile(marker) else ""
    if run and os.path.isdir(run):
        ti = data.get("tool_input") or {}
        summary = ti.get("command") or ti.get("file_path") or ti.get("notebook_path") \
            or ti.get("query") or ti.get("url") or ti.get("pattern") or ti.get("description") \
            or json.dumps(ti)[:200]
        row = {
            "ts": time.strftime("%Y-%m-%dT%H:%M:%S"),
            "agent": data.get("agent_type") or "manager",
            "agent_id": data.get("agent_id", ""),
            "tool": data.get("tool_name", ""),
            "input": str(summary)[:300],
        }
        with open(os.path.join(run, "events.jsonl"), "a") as f:
            f.write(json.dumps(row) + "\n")
except Exception:
    pass
sys.exit(0)
