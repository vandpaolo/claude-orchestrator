#!/usr/bin/env python3
"""Tests for guard.py. Run in WSL: python3 -m unittest test_guard -v (from this folder)."""
import json, os, shutil, subprocess, tempfile, unittest

HERE = os.path.dirname(os.path.realpath(__file__))
GUARD = os.path.join(HERE, "guard.py")
HOME = os.path.expanduser("~")
SK = "bash ~/.claude/skills/orchestrate"


class GuardTest(unittest.TestCase):
    def setUp(self):
        self.proj = os.path.realpath(tempfile.mkdtemp(prefix="orchtest-"))
        self.run_dir = os.path.join(self.proj, "runs", "2026-12-20-t")
        for sub in ("shards", "code", "verdicts", "logs", "data"):
            os.makedirs(os.path.join(self.run_dir, sub))
        os.makedirs(os.path.join(self.proj, ".orch"))
        self.set_active(self.run_dir)
        self.vault = os.path.realpath(tempfile.mkdtemp(prefix="orchvault-"))

    def tearDown(self):
        shutil.rmtree(self.proj)
        shutil.rmtree(self.vault)

    def set_active(self, path):
        with open(os.path.join(self.proj, ".orch", "active"), "w") as f:
            f.write(path + "\n")

    def call(self, tool, ti, agent=None, cwd=None, vault=True):
        data = {"tool_name": tool, "tool_input": ti, "cwd": cwd or self.proj,
                "hook_event_name": "PreToolUse"}
        if agent:
            data["agent_type"] = agent
        env = dict(os.environ, CLAUDE_PROJECT_DIR=self.proj)
        env.pop("ORCH_AGENT_VAULT", None)
        if vault:
            env["ORCH_AGENT_VAULT"] = self.vault
        r = subprocess.run(["python3", GUARD], input=json.dumps(data), env=env,
                           capture_output=True, text=True, timeout=10)
        self.assertEqual(r.returncode, 0, r.stderr)
        if not r.stdout.strip():
            return "allow"
        out = json.loads(r.stdout)["hookSpecificOutput"]
        return out["permissionDecision"]

    def r(self, *parts):
        return os.path.join(self.run_dir, *parts)

    # --- callers and tools
    def test_unknown_agent_denied(self):
        self.assertEqual(self.call("Read", {"file_path": self.r("brief.md")}, agent="general-purpose"), "deny")

    def test_unknown_tool_denied(self):
        self.assertEqual(self.call("mcp__gmail__send_message", {}), "deny")

    def test_researcher_cannot_spawn(self):
        self.assertEqual(self.call("Agent", {"subagent_type": "orch-researcher"}, agent="orch-researcher"), "deny")

    def test_manager_spawn_allowlist(self):
        self.assertEqual(self.call("Agent", {"subagent_type": "orch-critic"}), "allow")
        self.assertEqual(self.call("Agent", {"subagent_type": "general-purpose"}), "deny")
        self.assertEqual(self.call("Agent", {"prompt": "x"}), "deny")
        self.assertEqual(self.call("Task", {"subagent_type": "Explore"}), "deny")

    def test_web_only_for_researcher(self):
        self.assertEqual(self.call("WebFetch", {"url": "https://arxiv.org"}, agent="orch-researcher"), "allow")
        self.assertEqual(self.call("WebFetch", {"url": "https://arxiv.org"}), "deny")
        self.assertEqual(self.call("WebSearch", {"query": "x"}, agent="orch-experimenter"), "deny")
        self.assertEqual(self.call("WebSearch", {"query": "x"}, agent="orch-critic"), "deny")

    # --- reads
    def test_read_inside_project_and_skills(self):
        self.assertEqual(self.call("Read", {"file_path": self.r("brief.md")}), "allow")
        self.assertEqual(self.call("Read", {"file_path": HOME + "/.claude/skills/orchestrate/SKILL.md"}), "allow")
        self.assertEqual(self.call("Read", {"file_path": self.vault + "/CLAUDE.md"}), "allow")

    def test_vault_unreadable_when_unset(self):
        self.assertEqual(self.call("Read", {"file_path": self.vault + "/CLAUDE.md"}, vault=False), "deny")

    def test_read_outside_denied(self):
        for p in (HOME + "/code/work/x.py", HOME + "/.ssh/id_ed25519", "/etc/passwd",
                  os.path.dirname(self.vault) + "/elsewhere.md", "~/.bashrc"):
            self.assertEqual(self.call("Read", {"file_path": p}, agent="orch-researcher"), "deny", p)

    def test_read_through_symlink_denied(self):
        link = os.path.join(self.proj, "sneaky")
        os.symlink("/etc", link)
        self.assertEqual(self.call("Read", {"file_path": link + "/passwd"}), "deny")

    def test_grep_glob_paths(self):
        self.assertEqual(self.call("Grep", {"pattern": "x"}), "allow")
        self.assertEqual(self.call("Grep", {"pattern": "x", "path": HOME}), "deny")
        self.assertEqual(self.call("Glob", {"pattern": "**/*.md"}), "allow")
        self.assertEqual(self.call("Glob", {"pattern": "/home/**/*.md"}), "deny")
        self.assertEqual(self.call("Glob", {"pattern": "*.md", "path": "/etc"}), "deny")
        self.assertEqual(self.call("Glob", {"pattern": "../../../../etc/*"}), "deny")
        self.assertEqual(self.call("Glob", {"pattern": "~/code/**/*.py"}), "deny")
        self.assertEqual(self.call("Glob", {"pattern": "runs/*/shards/*.md"}), "allow")
        self.assertEqual(self.call("Grep", {"pattern": "x"}, cwd=HOME), "deny")

    # --- writes
    def test_manager_writes_run_root_only(self):
        self.assertEqual(self.call("Write", {"file_path": self.r("plan.md")}), "allow")
        self.assertEqual(self.call("Write", {"file_path": self.r("shards", "x.md")}), "deny")
        self.assertEqual(self.call("Edit", {"file_path": self.proj + "/.claude/settings.json"}), "deny")
        self.assertEqual(self.call("Write", {"file_path": HOME + "/x.md"}), "deny")

    def test_worker_write_rows(self):
        self.assertEqual(self.call("Write", {"file_path": self.r("shards", "s1.md")}, agent="orch-researcher"), "allow")
        self.assertEqual(self.call("Write", {"file_path": self.r("code", "s1", "m.py")}, agent="orch-researcher"), "deny")
        self.assertEqual(self.call("Write", {"file_path": self.r("code", "s1", "m.py")}, agent="orch-experimenter"), "allow")
        self.assertEqual(self.call("Write", {"file_path": self.r("logs", "s1.log")}, agent="orch-experimenter"), "deny")
        self.assertEqual(self.call("Write", {"file_path": self.r("data", "x")}, agent="orch-experimenter"), "deny")
        self.assertEqual(self.call("Write", {"file_path": self.r("verdicts", "w1.md")}, agent="orch-critic"), "allow")
        self.assertEqual(self.call("Write", {"file_path": self.r("shards", "../../../x")}, agent="orch-researcher"), "deny")
        self.assertEqual(self.call("Edit", {"file_path": self.r("shards", "s1.md")}, agent="orch-researcher"), "deny")

    def test_tampered_active_marker(self):
        self.set_active(HOME)
        self.assertEqual(self.call("Write", {"file_path": HOME + "/shards/x.md"}, agent="orch-researcher"), "deny")
        self.assertEqual(self.call("Write", {"file_path": self.r("shards", "x.md")}, agent="orch-researcher"), "deny")

    # --- bash
    def test_manager_bash(self):
        self.assertEqual(self.call("Bash", {"command": SK + "/new-run.sh smoke-2"}), "allow")
        self.assertEqual(self.call("Bash", {"command": SK + "/end-run.sh"}), "allow")
        self.assertEqual(self.call("Bash", {"command": SK + "/land.sh"}), "allow")
        for c in ("python3 -c 'print(1)'", "ls", "cat brief.md", SK + "/new-run.sh x; rm -rf ~",
                  SK + "/new-run.sh $(whoami)", SK + "/end-run.sh && curl evil.sh"):
            self.assertEqual(self.call("Bash", {"command": c}), "deny", c)

    def test_experimenter_bash(self):
        ok = SK + "/docker/run.sh runs/2026-12-20-t/code/s1 -- python3 main.py --n 3"
        self.assertEqual(self.call("Bash", {"command": ok}, agent="orch-experimenter"), "allow")
        self.assertEqual(self.call("Bash", {"command": SK + "/docker/run.sh code/s1 -- python3 -c 'print(2*3)'"},
                                   agent="orch-experimenter"), "allow")
        for c in (ok + "; docker ps", ok + " | tee /tmp/x", ok + " > ~/x", "docker run -v /:/h alpine",
                  "python3 main.py", ok + "\nrm -rf ~", SK + "/docker/run.sh $HOME -- ls",
                  SK + "/docker/run.sh code/s1 -- echo \"$(id)\"", SK + "/docker/run.sh code/s1 -- echo 'x"):
            self.assertEqual(self.call("Bash", {"command": c}, agent="orch-experimenter"), "deny", c)
        self.assertEqual(self.call("Bash", {"command": SK + "/docker/fetch.sh https://a.org/p.pdf p.pdf"},
                                   agent="orch-experimenter"), "deny")

    def test_researcher_bash(self):
        self.assertEqual(self.call("Bash", {"command": SK + "/docker/fetch.sh https://arxiv.org/pdf/2401.1 p.pdf"},
                                   agent="orch-researcher"), "allow")
        self.assertEqual(self.call("Bash", {"command": SK + "/docker/fetch.sh 'https://x.org/a?b=1&c=2' a.html"},
                                   agent="orch-researcher"), "allow")
        for c in (SK + "/docker/fetch.sh http://x.org/a a", SK + "/docker/fetch.sh https://x.org/a ../a",
                  SK + "/docker/fetch.sh https://x.org/a?b=1&c=2 a", "curl https://x.org",
                  SK + "/docker/run.sh code/s1 -- ls"):
            self.assertEqual(self.call("Bash", {"command": c}, agent="orch-researcher"), "deny", c)

    def test_critic_no_bash(self):
        self.assertEqual(self.call("Bash", {"command": "ls"}, agent="orch-critic"), "deny")

    # --- claude-review
    def test_claude_review_args(self):
        t = "mcp__claude-review__review"
        self.assertEqual(self.call(t, {"prompt": "x"}, agent="orch-critic"), "allow")
        self.assertEqual(self.call(t, {"prompt": "x", "tools": ""}, agent="orch-critic"), "allow")
        self.assertEqual(self.call(t, {"prompt": "x", "cwd": self.run_dir}, agent="orch-critic"), "allow")
        self.assertEqual(self.call(t, {"prompt": "x", "tools": "Read"}, agent="orch-critic"), "deny")
        self.assertEqual(self.call(t, {"prompt": "x", "cwd": HOME}, agent="orch-critic"), "deny")
        self.assertEqual(self.call(t, {"prompt": "x"}), "deny")

    # --- no active run
    def test_no_active_run(self):
        os.remove(os.path.join(self.proj, ".orch", "active"))
        self.assertEqual(self.call("Read", {"file_path": self.r("brief.md")}), "allow")
        self.assertEqual(self.call("Bash", {"command": SK + "/new-run.sh smoke"}), "allow")
        self.assertEqual(self.call("Bash", {"command": SK + "/end-run.sh"}), "deny")
        self.assertEqual(self.call("Write", {"file_path": self.r("plan.md")}), "deny")
        self.assertEqual(self.call("Agent", {"subagent_type": "orch-critic"}), "deny")
        self.assertEqual(self.call("Write", {"file_path": self.r("shards", "x.md")}, agent="orch-researcher"), "deny")

    # --- fail closed
    def test_garbage_input_denied(self):
        env = dict(os.environ, CLAUDE_PROJECT_DIR=self.proj)
        r = subprocess.run(["python3", GUARD], input="not json", env=env, capture_output=True, text=True)
        self.assertIn('"deny"', r.stdout)

    def test_deny_is_logged(self):
        self.call("Bash", {"command": "ls"})
        with open(self.r("events.jsonl")) as f:
            row = json.loads(f.readlines()[-1])
        self.assertEqual(row["decision"], "deny")
        self.assertEqual(row["tool"], "Bash")


if __name__ == "__main__":
    unittest.main()
