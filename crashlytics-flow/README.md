# crashlytics-flow

🌐 **English** | [한국어](README.ko.md)

[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](../LICENSE)
[![Claude Code](https://img.shields.io/badge/Claude%20Code-Plugin-orange)](https://github.com/anthropics/claude-code)

> A Claude Code plugin that turns Firebase Crashlytics crashes into GitHub Issues and opens a fix PR for each issue.
> **This is a personal project, not an official Anthropic product.**

## Skills

| Skill                      | Invocation                                                 | Purpose                                                                                                                   |
| -------------------------- | ---------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------- |
| `crashlytics-to-issue`     | `/crashlytics-flow:crashlytics-to-issue`                   | Syncs unresolved Firebase Crashlytics crashes/ANRs into GitHub Issues with automatic regression detection.                |
| `crashlytics-issue-to-fix` | `/crashlytics-flow:crashlytics-issue-to-fix [<issue#>...]` | Analyzes Crashlytics-linked GitHub Issues in isolated git worktrees and opens one PR per issue for batch review and merge. |

## Installation

### From the marketplace (recommended)

Open Claude Code and run inside a session:

```shell
/plugin marketplace add cyb9701/claude-plugins
/plugin install crashlytics-flow@choiyubin
/reload-plugins
```

### Local development

```bash
git clone https://github.com/cyb9701/claude-plugins.git
claude --plugin-dir ./claude-plugins/crashlytics-flow
```

To apply changes without restarting:

```shell
/reload-plugins
```

## Permissions

Both skills follow Claude Code's standard permission flow: pick `Yes, and don't ask again` on the first invocation in a project to silence subsequent prompts.

## Prerequisites

- Claude Code (latest version with plugin system support)
- Firebase MCP tools (`mcp__firebase__*`) enabled
- GitHub CLI (`gh`) authenticated — verify with `gh auth status`
- `git` 2.5+ (required for worktree-based operation in `crashlytics-issue-to-fix`)
- First run triggers an interactive setup to select project, app, repository, and labels

See each skill's `references/installation.md` for detailed setup instructions.

## Usage

### Sync Crashlytics crashes to GitHub Issues

```shell
/crashlytics-flow:crashlytics-to-issue
```

### Auto-fix Crashlytics issues from GitHub

```shell
# Process all issues found by label
/crashlytics-flow:crashlytics-issue-to-fix

# Target specific issues
/crashlytics-flow:crashlytics-issue-to-fix 150 151 152
```

## Configuration Storage

Even with a single `user`-scope installation, both skills persist per-user **and per-project** setup results (Firebase project ID, GitHub repo, label selections, etc.) in a separate location from the bundled defaults. Plugin updates replace the bundled defaults but never overwrite user data, and each project gets its own isolated subdirectory so multiple projects on the same machine never overwrite each other — this is what makes `user`-scope installation safe by default.

| Path                                                                    | Role                                                          | Survives update?   |
| ----------------------------------------------------------------------- | ------------------------------------------------------------- | ------------------ |
| `${CLAUDE_SKILL_DIR}/config.json`                                       | Bundled defaults template (severity thresholds, retry policy) | Replaced on update |
| `${CLAUDE_PLUGIN_DATA}/<skill-name>/projects/<PROJECT_KEY>/config.json` | Per-user + per-project setup results                          | Preserved          |

`${CLAUDE_PLUGIN_DATA}` resolves to `~/.claude/plugins/data/crashlytics-flow*/` (suffix varies by marketplace ID).

> **Coming from `easy-claude-code`**: renaming the plugin changes its data folder. To keep your existing setup, copy `crashlytics-to-issue/` and `crashlytics-issue-to-fix/` from `~/.claude/plugins/data/easy-claude-code*/` into the new `crashlytics-flow*/` folder. Otherwise the first run asks for setup again.

`<PROJECT_KEY>` is auto-extracted at invocation time, in this priority order:

1. `git remote get-url origin` parsed to `<owner>-<repo>` (e.g., `cyb9701-my-app`)
2. Fallback: `git rev-parse --show-toplevel` basename
3. Final fallback: `pwd` basename

This per-project keying lets the same user work across multiple projects (company repo, personal repo, OSS forks) without their Crashlytics setups overwriting each other. On first run, if the current project's user store is empty, the skill copies the bundled defaults and starts the interactive setup automatically.

To re-run setup:

```shell
/crashlytics-flow:crashlytics-to-issue --reconfigure
/crashlytics-flow:crashlytics-issue-to-fix --reconfigure
```

## Directory Structure

```
crashlytics-flow/
├── .claude-plugin/
│   └── plugin.json
├── README.md
├── README.ko.md
└── skills/
    ├── crashlytics-issue-to-fix/
    │   ├── SKILL.md
    │   ├── config.json
    │   └── references/
    └── crashlytics-to-issue/
        ├── SKILL.md
        ├── config.json
        └── references/
```

Runtime user data (`~/.claude/plugins/data/crashlytics-flow*/`) is not bundled — it is created automatically on first setup.

## License

MIT
