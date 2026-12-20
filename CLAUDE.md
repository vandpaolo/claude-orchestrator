# claude-orchestrator

Public repo. Before every commit, check that nothing private is staged:
- no absolute home paths (`/home/<user>`, `/mnt/c/Users/<user>`): use env vars or config with an example file;
- no transcripts, `runs/`, `events.jsonl`, logs, vault content;
- no emails, tokens, keys. Run `gitleaks detect` (or `git diff --cached | grep -nE '/home/|/mnt/c/Users|@gmail'`) first.

## Layout
- `orchestrate/`: the skill. `~/.claude/skills/orchestrate` and `~/.claude/agents/orch-*.md` symlink here. Tests: `hooks/` `python3 -m unittest test_guard`, `bash docker/test_wrappers.sh`, `bash test_land.sh`.
- `ui/`: inspection UI, based on claude-devtools (MIT, see NOTICE). Our code, no upstream link.
- `docs/`: plans and decisions.
- Runs live in a workspace outside the repo (default `~/code/sandbox/orch`).

## Rules
- Show diffs before changing `policy.json`, settings, agent files or `SKILL.md`.
- Run all three test suites before claiming orchestrate changes work.
- Commit or push only when asked.
