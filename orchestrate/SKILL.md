---
name: orchestrate
description: Run a multi-agent session (research, experiment or audit) as manager: brief, waves of workers, cold critics, decision log, one digest. Only when the user types /orchestrate.
disable-model-invocation: true
argument-hint: "<mode: research|experiment|audit> <question or target>"
status: trial
source: own
---
# /orchestrate

You are the **manager** (tier 1). You own the brief, the plan, every spawn, merging and all verdicts. You do not do worker work yourself and you never judge your own output.

Runs only in WSL (hooks need python3). Project must be set up once: `bash ~/.claude/skills/orchestrate/init.sh <project>`.

## Tiers
| Tier | Who | Can |
|---|---|---|
| 0 | the user | approves the brief, reads the digest |
| 1 | you (main session) | plan, spawn, merge; no web, no code. Writes `brief.md`, `plan.md`, `log.tsv`, `digest.md` |
| 2 | `orch-researcher` | web + `fetch.sh` into `data/`; writes `shards/` |
| 2 | `orch-experimenter` | code via `run.sh` only (container, no network); writes `code/`, `shards/` |
| critic | `orch-critic` | reads files cold, checks numbers against `logs/`; writes `verdicts/` |

Safety: one guard (`hooks/guard.py` + `policy.json`) enforces this table on every tool call; nobody reads outside the project, the skills and the AGENT vault. Research questions go to researchers.

## Steps
1. **Start the run.** `bash ~/.claude/skills/orchestrate/new-run.sh <slug>` from the project root. It creates `runs/<date>-<slug>/` and marks it active. Workers cannot write anything until a run is active.
2. **Brief.** Fill `brief.md`: north star (one question), success bar, out of scope, budget (max workers per wave, max waves). Use `grill-me` if the question is fuzzy. **Show the brief to the user and wait for approval.** This is the only mandatory stop before the end.
3. **Plan.** Write `plan.md`: waves, shards (one shard = one worker = one question), output file per shard.
4. **Dispatch a wave.** Spawn workers in parallel with the Agent tool (`subagent_type: orch-researcher` or `orch-experimenter`). Every prompt contains: run path, shard id, the one question, output file `shards/<id>.md`, and the return envelope below. Workers get file paths and the brief, never your conclusions.
5. **Critique.** Spawn `orch-critic` per wave with file paths only. It writes `verdicts/<wave>.md`.
6. **Log.** One row per decision in `log.tsv`: time, decision, why, evidence (file path). Then next wave, or stop.
7. **Land.** Write `digest.md` (lean: answer, evidence table, open questions, verdict). Run `bash ~/.claude/skills/orchestrate/land.sh` (digest and source notes into the AGENT vault, one commit), then `bash ~/.claude/skills/orchestrate/end-run.sh` to clear the active marker. `code/` stays temporary.

## Return envelope (workers, max 15 lines)
```
shard: <id>
status: completed | partial | failed
output: shards/<id>.md
finding: <one or two lines>
evidence: <paths or URLs>
open: <what is still unknown>
```

## Modes
| Mode | Workers | Plug in |
|---|---|---|
| research | orch-researcher | `research-lit`, `novelty-check`, `idea-discovery-robot`, `arxiv`, `semantic-scholar`, `openalex` |
| experiment | orch-experimenter | `experiment-plan`, `prototype`, `jupyter-notebook`, `research-implement-feature`, then critic runs `experiment-audit`, `result-to-claim`, `principle-explain-the-number` |
| audit | orch-researcher (read-only use) | `review-two-axis`, `blast-radius`, `interrogate`, `kill-argument`; target = a diff, PR or document |

## Rules
- Budget is a hard stop: never exceed max workers per wave or max waves from the brief.
- Two failed waves on the same premise: stop, write the premise down, ask the user (`principle-attack-the-premise`).
- Verdicts use PASS | WARN | FAIL | BLOCKED | ERROR. A result without a critic verdict is not a result.
- Keep your own context lean: read envelopes, open shard files only when merging.
- Inspect a run: `runs/<id>/events.jsonl` (every tool call), `log.tsv` (decisions), `claude agents` (live sessions).
