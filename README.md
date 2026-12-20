# claude-orchestrator

Run multi-agent Claude Code sessions safely and unattended, and inspect what the agents do.

Two parts:

- `orchestrate/`: the `/orchestrate` skill. A manager agent splits a task, spawns researcher, experimenter and critic agents, and lands the result. Every tool call passes one guard (`hooks/guard.py` + `policy.json`). Code runs only in a container with no network, downloads only through a fetch wrapper.
- `ui/`: a web UI to inspect Claude Code sessions and orchestrate runs, live and afterwards. Based on [claude-devtools](https://github.com/matt1398/claude-devtools) (MIT).

Status: early, personal project. Not ready for others to use.

## License
MIT, see `LICENSE`. `ui/` includes code from claude-devtools, see `NOTICE`.
