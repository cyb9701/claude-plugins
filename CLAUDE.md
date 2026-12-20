# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repo is

A Claude Code plugin marketplace named `choiyubin` (`.claude-plugin/marketplace.json`). Each top-level folder with a `.claude-plugin/plugin.json` is one plugin:

- `choiyubin-skills/` — personal workflow skills (`prompt-refine`, `spec-handoff`, `skill-tree`, `git-tidy`, `impl-check`, `setup-code-review-layers`, `maintain-code-review-layers`) plus the `impl-check-runner` agent.
- `crashlytics-flow/` — `crashlytics-to-issue` and `crashlytics-issue-to-fix`.

There is no build step. Skills are Markdown instructions (`SKILL.md`, `references/`) with helper scripts (Python 3 stdlib, bash, one `.mjs`).

## Commands

```bash
# Validate marketplace and plugin manifests (run before every commit)
claude plugin validate .

# Load a plugin locally without installing; /reload-plugins picks up edits
claude --plugin-dir ./choiyubin-skills

# git-tidy scenario tests (temporary fixture repos under $TMPDIR, last line "PASSED: 실패 0개")
python3 choiyubin-skills/skills/git-tidy/tests/run_tests.py

# commit gate template test (temporary repo, last line "결과: PASS 34, FAIL 0")
bash choiyubin-skills/skills/setup-code-review-layers/playbook/templates/scripts/commit-gate-test.sh

# push guard (pre-push hook) template test (temporary repo, last line "결과: PASS 33, FAIL 0")
bash choiyubin-skills/skills/setup-code-review-layers/playbook/templates/scripts/push-guard-test.sh

# cherry-pick.sh (release branch filter/verify) template test (temporary repo, last line "결과: PASS 23, FAIL 0")
bash choiyubin-skills/skills/setup-code-review-layers/playbook/templates/scripts/cherry-pick-test.sh
```

`evals/evals.json` files (`prompt-refine`, `spec-handoff`, `setup-code-review-layers`, `maintain-code-review-layers`) are skill-creator eval sets, not runnable tests.

## Conventions that span files

- **Every skill sets `disable-model-invocation: true`.** Skills run only from their slash command `/<plugin>:<skill>`. Keep this when adding skills, and keep the READMEs' statement about it true.
- **Skill paths:** scripts reference their own files through `${CLAUDE_SKILL_DIR}`. Exception: `hooks` in SKILL.md frontmatter, where `${CLAUDE_SKILL_DIR}` does not expand (exit 127); use `${CLAUDE_PLUGIN_ROOT}/skills/<skill>/...` and make the command a no-op when the file is missing (see `git-tidy`). Per-user persistent state goes in `${CLAUDE_PLUGIN_DATA}` (crashlytics skills copy the bundled `config.json` into `${CLAUDE_PLUGIN_DATA}/<skill>/projects/<owner>-<repo>/config.json`). Never hardcode project values in `SKILL.md` or `references/`.
- **Marketplace name is load-bearing.** `choiyubin-skills/agents/impl-check-runner.md` falls back to `$HOME/.claude/plugins/cache/choiyubin/choiyubin-skills/`. Renaming the marketplace or plugin breaks that path.
- **`git-tidy` permissions:** `allowed-tools` permits only `scripts/scan.py` and `scripts/apply.py`. All deletions must go through `apply.py`, which re-checks state and keeps deleted branches under `refs/git-tidy/trash/`.
- **`setup-code-review-layers/playbook/templates/`** is copied verbatim into target projects by `scripts/install.sh`. Its `.claude/`, `.github/`, `CLAUDE.md` belong to the target project, not to this repo.

## Docs and versioning

- Each plugin has `README.md` (English) and `README.ko.md` (Korean); the root has the same pair. Change both together. The root README Plugins table, `marketplace.json` `description`, and `plugin.json` `description` repeat the same one-line description — keep them in sync.
- `SKILL.md`, `references/`, and script comments are written in Korean; READMEs in English and Korean.
- When a plugin changes, bump `version` in its `plugin.json` and put the new version in the commit subject: `type(<plugin>): summary (x.y.z)`.
- Adding a plugin: follow "Adding a Plugin" in `README.md` (folder layout, `plugin.json`, `marketplace.json` entry, README tables, `claude plugin validate .`). Plugin names cannot start with `claude-`.
