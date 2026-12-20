#!/usr/bin/env python3
"""PreToolUse guard for /orchestrate: one policy (policy.json) for every caller.

Wired once in the project's settings (matcher "*"), so it sees the main session
(role "manager") and every subagent (role = agent_type). A call is allowed only
if the caller's role lists the tool and the call stays inside the role's read,
write, Bash and spawn rows. Everything else is denied, and so is any error
(fail closed). Allowing here only means "not blocked": the normal permission
rules and the bwrap sandbox still apply after this hook.
"""
import fnmatch, json, os, re, sys, time

HERE = os.path.dirname(os.path.realpath(__file__))
READ_TOOLS = {"Read", "Grep", "Glob"}
WRITE_TOOLS = {"Write", "Edit", "NotebookEdit"}
AGENT_TOOLS = {"Agent", "Task"}
# Outside single quotes these let one command carry another, expand, or redirect.
SHELL_META = re.compile(r'[;&|`$<>"\\(){}\n\r]')

run_for_log = ""


def emit_deny(reason, tool=""):
    if run_for_log:
        try:
            with open(os.path.join(run_for_log, "events.jsonl"), "a") as f:
                f.write(json.dumps({"ts": time.strftime("%Y-%m-%dT%H:%M:%S"),
                                    "agent": AGENT or "manager", "tool": tool,
                                    "decision": "deny", "reason": reason[:300]}) + "\n")
        except Exception:
            pass
    print(json.dumps({"hookSpecificOutput": {
        "hookEventName": "PreToolUse",
        "permissionDecision": "deny",
        "permissionDecisionReason": f"[orchestrate guard] {reason}"}}))
    sys.exit(0)


def real(path, cwd):
    p = os.path.expanduser(path)
    if not os.path.isabs(p):
        p = os.path.join(cwd, p)
    return os.path.realpath(p)


def under(path, root):
    root = root.rstrip("/")
    return path == root or path.startswith(root + "/")


def find_project(cwd):
    env = os.environ.get("CLAUDE_PROJECT_DIR")
    if env and os.path.isdir(os.path.join(env, ".orch")):
        return os.path.realpath(env)
    d = os.path.realpath(cwd)
    while True:
        if os.path.isdir(os.path.join(d, ".orch")):
            return d
        parent = os.path.dirname(d)
        if parent == d:
            return ""
        d = parent


def active_run(project):
    """The marker lives in the writable project, so trust it only under runs/."""
    try:
        r = os.path.realpath(open(os.path.join(project, ".orch", "active")).read().strip())
    except Exception:
        return ""
    return r if os.path.isdir(r) and under(r, os.path.join(project, "runs")) and r != os.path.join(project, "runs") else ""


def bash_ok(cmd, forms):
    """Exact form only: the whole command matches one allowed pattern, and nothing
    outside single quotes can chain, expand or redirect."""
    outside = re.sub(r"'[^']*'", "''", cmd)
    if "'" in outside.replace("''", "") or SHELL_META.search(outside):
        return False
    return any(re.fullmatch(f, cmd) for f in forms)


def expand_root(r, subst, cwd):
    """{skills}: ~/.claude/skills plus the real folder behind each skill in it
    (skills are often symlinks). {agent_vault}: $ORCH_AGENT_VAULT, none if unset."""
    if r == "{skills}":
        base = os.path.expanduser("~/.claude/skills")
        names = os.listdir(base) if os.path.isdir(base) else []
        return [real(base, cwd)] + [real(os.path.join(base, n), cwd) for n in names]
    if r == "{agent_vault}":
        v = os.environ.get("ORCH_AGENT_VAULT", "")
        return [real(v, cwd)] if v else []
    return [real(subst(r), cwd)]


AGENT = ""
try:
    data = json.load(sys.stdin)
    with open(os.path.join(HERE, "policy.json")) as f:
        policy = json.load(f)
except Exception:
    emit_deny("unreadable hook input or policy, blocked (fail closed)")

try:
    AGENT = data.get("agent_type") or ""
    role_name = AGENT or "manager"
    tool = data.get("tool_name", "")
    ti = data.get("tool_input") or {}
    cwd = data.get("cwd") or os.getcwd()

    project = find_project(cwd)
    if not project:
        emit_deny("not inside an orchestrate project (no .orch/)", tool)
    run = active_run(project)
    run_for_log = run

    role = policy["roles"].get(role_name)
    if role is None:
        emit_deny(f"agent '{role_name}' has no row in the policy", tool)

    if run:
        tools, bash_names = role["tools"], role.get("bash", [])
    elif role_name == "manager":
        tools, bash_names = policy["no_run"]["tools"], policy["no_run"]["bash"]
    else:
        tools, bash_names = [], []
    tools = policy["always_tools"] + tools
    if not any(fnmatch.fnmatchcase(tool, t) for t in tools):
        why = "no active run: start one with new-run.sh" if not run else f"{role_name} may not use {tool}"
        emit_deny(why, tool)

    subst = lambda s: s.replace("{project}", project).replace("{run}", run or "/nonexistent")
    read_roots = [root for r in policy["read_roots"] for root in expand_root(r, subst, cwd)]

    if tool in READ_TOOLS:
        targets = []
        if tool == "Read":
            targets.append(ti.get("file_path") or "")
        else:
            base = ti.get("path") or cwd
            targets.append(base)
            if tool == "Glob":
                # The fixed part of the pattern can leave the base ("/etc/*", "../../x/*").
                prefix = re.split(r"[*?\[{]", ti.get("pattern") or "", maxsplit=1)[0]
                prefix = prefix if prefix.endswith("/") else os.path.dirname(prefix)
                targets.append(os.path.join(real(base, cwd), os.path.expanduser(prefix)) if prefix else base)
        for t in targets:
            if not t:
                emit_deny("no path given", tool)
            p = real(t, cwd)
            if not any(under(p, root) for root in read_roots):
                emit_deny(f"{p} is outside the readable folders", tool)
        sys.exit(0)

    if tool in WRITE_TOOLS:
        p = real(ti.get("file_path") or ti.get("notebook_path") or "", cwd)
        for w in role.get("write", []):
            w_real = real(subst(w), cwd)
            if (w.endswith("/") and under(p, w_real) and p != w_real) or p == w_real:
                sys.exit(0)
        emit_deny(f"{p} is outside {role_name}'s writable folders", tool)

    if tool == "Bash":
        forms = [policy["bash_forms"][n] for n in bash_names]
        if bash_ok(ti.get("command", ""), forms):
            sys.exit(0)
        emit_deny(f"{role_name} may only run: {', '.join(bash_names) or 'nothing'} (exact form, no chaining)", tool)

    if tool in AGENT_TOOLS:
        if ti.get("subagent_type") in role.get("agents", []):
            sys.exit(0)
        emit_deny(f"may only spawn {role.get('agents', [])}", tool)

    if tool.startswith("mcp__claude-review__"):
        if ti.get("tools") not in (None, ""):
            emit_deny("claude-review must run with no tools", tool)
        if ti.get("cwd") not in (None, "") and not under(real(ti["cwd"], cwd), project):
            emit_deny("claude-review cwd must be inside the project", tool)
        sys.exit(0)

    sys.exit(0)  # listed tool with no path or command to check (WebSearch, Skill, ...)
except SystemExit:
    raise
except Exception as e:
    emit_deny(f"guard error, blocked (fail closed): {e!r}")
