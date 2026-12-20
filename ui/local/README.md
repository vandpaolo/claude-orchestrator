# Local setup

Based on [matt1398/claude-devtools](https://github.com/matt1398/claude-devtools) (copied at bfc6ab8, MIT, see `../NOTICE`).

- Start: `docker compose -f local/compose.yml up -d --build`, then open http://localhost:3456 (also from Windows).
- Stop: `docker compose -f local/compose.yml down`.
- Isolation: the app sits on an internal network (no outbound); a socat proxy only forwards `127.0.0.1:3456`. Only `~/.claude/projects` is mounted, read-only.
