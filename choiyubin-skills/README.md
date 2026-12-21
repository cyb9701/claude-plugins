# choiyubin-skills

🌐 **English** | [한국어](README.ko.md)

[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](../LICENSE)
[![Claude Code](https://img.shields.io/badge/Claude%20Code-Plugin-orange)](https://github.com/anthropics/claude-code)

> Skills I build for my own Claude Code workflow: prompt refinement, spec writing, skill discovery, git worktree cleanup, post-implementation checks, and code review layer setup and maintenance.
> **This is a personal project, not an official Anthropic product.**

## Skills

| Skill           | Invocation                                                               | Purpose                                                                                                                                                                                     |
| --------------- | ------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `prompt-refine` | `/choiyubin-skills:prompt-refine <text or file>`                         | Reorganizes a draft prompt into a meta prompt: sorts its sentences into XML tags (role, context, input, task, constraints, done criteria, output format) and edits the wording so an agent reads it one way. Adds nothing the draft does not say, and lists what it changed. |
| `spec-handoff`  | `/choiyubin-skills:spec-handoff <requirements or file path>`                     | Turns a plan or requirements into a spec an implementation agent in another session can build from alone: organizes the request, settles open decisions with `grilling` and `domain-modeling`, writes requirements, decisions, and runnable success criteria to `specs/<date>-<name>/spec.md`, has a fresh subagent review it, and prints a hand-off prompt that names no particular agent, so the implementing agent picks its own approach. |
| `skill-tree`    | `/choiyubin-skills:skill-tree [<lang>] [<query>]`                        | Prints a Markdown table of all active plugin, user, and project skills. Supports keyword filtering and ISO language description translation.                                               |
| `git-tidy`      | `/choiyubin-skills:git-tidy [all \| <repo path>] [dry-run] [no-fetch]`   | Finds git worktrees and branches (local and remote) of finished work, shows them in a table, and deletes only the ones you pick. Handles worktrees made by the CLI, paseo, orca, and Claude desktop. |
| `impl-check`    | `/choiyubin-skills:impl-check [doc paths…] [scope] [requirements]`       | Checks and fixes a finished change in order: simplify → code-review (plus a requirements check when you pass docs) → lint·typecheck·test → runtime verification. A separate subagent runs the checks. |
| `setup-code-review-layers` | `/choiyubin-skills:setup-code-review-layers [scope or request]` | Sets up layers 1–5 of the code review layer playbook in the current project: pre-PR checks, required CI (plus a post-merge trunk CI that opens an issue on failure) and PR template, AI review on every PR, security review, and risk tiers with human approval. It can resume a partial setup or only check the current state. |
| `maintain-code-review-layers` | `/choiyubin-skills:maintain-code-review-layers [target or request]` | Keeps those layers in step with the project after setup: finds the files setup wrote from the project (`scripts/check.sh`, the `verify` skill, `REVIEW.md` paths, `.github/risk-paths`, the risk prompt examples, the setup action and CI runner) that went stale as packages, run commands, folders, or tool versions changed, collects review rule candidates through the project's `review-rules` procedure, and fixes only the items you pick in a PR. When the plugin ships newer templates, it also updates the template-copied files in a separate PR, following the setup skill's template update procedure. It can also only report. |

All seven skills set `disable-model-invocation: true`, so they run only from their slash command. A natural-language request does not start them.

## Installation

### From the marketplace (recommended)

Open Claude Code and run inside a session:

```shell
/plugin marketplace add cyb9701/claude-plugins
/plugin install choiyubin-skills@choiyubin
/reload-plugins
```

### Local development

```bash
git clone https://github.com/cyb9701/claude-plugins.git
claude --plugin-dir ./claude-plugins/choiyubin-skills
```

Run `/reload-plugins` to apply changes without restarting.

## Prerequisites

| Skill           | Needs                                                                                                                                                                  |
| --------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `prompt-refine` | Nothing. It works on the draft only: it does not read the project, run commands, or ask questions. If you pass a file path, it reads only that file.                                                |
| `spec-handoff`  | The `mattpocock-skills` plugin for `grilling` and `domain-modeling`. Without it, the skill runs the `grilling` interview itself, reads an existing `GLOSSARY.md` without changing it, and creates no glossary or ADRs. It writes only under `specs/`, plus `GLOSSARY.md` and `docs/adr/` when `domain-modeling` runs. It never commits. |
| `skill-tree`    | `python3` (standard library only)                                                                                                                                      |
| `git-tidy`      | `python3`, `git`. It uses `gh`, `paseo`, `orca`, and `lsof` when present. Worktrees of a tool that does not answer are marked "leave alone".                            |
| `impl-check`    | `git`. Runtime verification uses ego-browser for web targets and `adb` / `xcrun simctl` for mobile targets. The runner agent `choiyubin-skills:impl-check-runner` ships with the plugin. |
| `setup-code-review-layers` | `git`, `jq`, authenticated `gh`, git 2.31+ (commit gate). Layers 2–5 need a GitHub remote. Its first step, `preflight.sh`, checks these conditions and changes nothing. |
| `maintain-code-review-layers` | A project already set up with `setup-code-review-layers` (it reuses that skill's playbook and scripts from the same plugin). `git`; authenticated `gh` for PR labels, CI times, and review threads. Its diagnosis script, `drift.sh`, only reads. |

## Permissions

`skill-tree` uses the `` !`<command>` `` pre-execution syntax. The Python script runs before Claude reads the skill, so no permission prompt appears.

`git-tidy` allows only its own `scripts/scan.py` and `scripts/apply.py` through `allowed-tools`. Every deletion goes through `apply.py`, which re-checks state right before deleting and keeps deleted branches under `refs/git-tidy/trash/` for 30 days. Its skill-scoped hooks (`scripts/show_report.py`) make the table show up in the chat: after a scan they tell Claude to write the table into its reply, continue that reply into the question step (`Stop`), and block a question asked before the table is shown (`PreToolUse`). They never run git or delete anything.

The other skills follow Claude Code's standard permission flow.

## Usage

```shell
# Refine a prompt
/choiyubin-skills:prompt-refine Rewrite this: "please review my code"

# Write a spec to hand to an implementation agent
/choiyubin-skills:spec-handoff docs/feature-request.md

# List active skills (keyword filter, translated descriptions)
/choiyubin-skills:skill-tree
/choiyubin-skills:skill-tree crashlytics
/choiyubin-skills:skill-tree ja prompt

# Clean up finished worktrees and branches
/choiyubin-skills:git-tidy
/choiyubin-skills:git-tidy all dry-run

# Check staged changes against a design doc
/choiyubin-skills:impl-check docs/plan.md staged

# Set up code review layers (scope, resume, or check only)
/choiyubin-skills:setup-code-review-layers
/choiyubin-skills:setup-code-review-layers 계층 1까지
/choiyubin-skills:setup-code-review-layers 점검만

# Re-align the layers after the project changed (report only, or one target)
/choiyubin-skills:maintain-code-review-layers
/choiyubin-skills:maintain-code-review-layers 점검만
/choiyubin-skills:maintain-code-review-layers verify만
```

`skill-tree` scans three locations and merges them into one table. When a language code is the first argument, only the **Description** column is translated; plugin and skill names stay as-is.

| Source         | Location                                                           |
| -------------- | ------------------------------------------------------------------ |
| Plugin skills  | `~/.claude/plugins/cache/<marketplace>/<plugin>/<version>/skills/` |
| User skills    | `~/.claude/skills/`                                                |
| Project skills | `.claude/skills/` (current working directory)                      |

`impl-check` keeps its records (`decisions.tsv`, evidence, `report.md`) under `.git/impl-check/` of the checked repository. git does not track that folder, so the records never enter the next check's scope.

## Directory Structure

```
choiyubin-skills/
├── .claude-plugin/
│   └── plugin.json
├── agents/
│   └── impl-check-runner.md   # check runner that impl-check spawns
├── README.md
├── README.ko.md
└── skills/
    ├── git-tidy/
    │   ├── SKILL.md
    │   ├── references/
    │   ├── scripts/           # scan.py, apply.py, tidylib.py
    │   └── tests/             # run_tests.py (runs against temporary fixture repos)
    ├── impl-check/
    │   ├── SKILL.md
    │   ├── references/        # pipeline.md and per-stage docs
    │   └── scripts/
    ├── maintain-code-review-layers/
    │   ├── SKILL.md
    │   ├── evals/
    │   └── scripts/           # drift.sh (read-only diagnosis)
    ├── prompt-refine/
    │   ├── SKILL.md
    │   └── evals/
    ├── setup-code-review-layers/
    │   ├── SKILL.md
    │   ├── evals/
    │   ├── playbook/          # playbook, test records, and templates/ copied into the project
    │   └── scripts/           # section.sh, preflight.sh, install.sh, ...
    ├── skill-tree/
    │   ├── SKILL.md
    │   └── list-skills.py
    └── spec-handoff/
        ├── SKILL.md
        ├── evals/
        └── references/        # spec-template.md
```

## License

MIT
