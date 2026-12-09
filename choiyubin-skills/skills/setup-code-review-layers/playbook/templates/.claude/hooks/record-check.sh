#!/bin/bash
# record-check.sh: 이 세션에서 /code-review 나 verify skill 을 실행했다는 사실을 기록한다.
#
# 이 hook 이 있는 이유:
#   .githooks/commit-msg 가 commit 마다 "어떻게 검증했는가"를 표시하고(commit 표시),
#   검증이 없는 세션의 commit 을 기록하거나 막는다(commit gate).
#   git hook 은 Claude 의 대화를 볼 수 없다. 그래서 Claude Code 의 hook 이 실행 사실을 파일에 남기고,
#   git hook 이 그 파일을 읽는다.
#
# 이벤트를 두 개 쓰는 이유 (.claude/settings.json 이 부른다):
#   UserPromptExpansion   내가 /code-review 나 /verify 를 직접 입력했을 때. 이 경로는 Skill 도구를 거치지 않는다.
#   PostToolUse (Skill)   Claude 가 Skill 도구로 skill 을 호출했을 때.
#
# PreToolUse hook 을 쓰지 않는 이유:
#   프로젝트에 shell 명령에 대한 PreToolUse hook 이 있으면 /ship 과 /steward 의 watch 가 시작되지 않는다.
#   이 hook 은 기록만 하고 아무것도 막지 않는다. 막는 일은 git 의 commit-msg hook 이 한다.
#
# 기록하는 이름:
#   code-review          번들 /code-review
#   verify, <폴더>:verify 프로젝트의 verify skill. 모노레포에서는 패키지 폴더의 verify skill 도 포함한다.
#   플러그인의 code-review (예: <플러그인>:code-review) 는 다른 skill 이라서 기록하지 않는다.
#
# 기록은 "실행을 시작했다"는 뜻이다. 통과했다는 뜻이 아니다.
#
# 기록 위치: <git common dir>/claude-verification/session-<세션 ID>
#   .git 안에 두는 이유: commit 되지 않고, worktree 가 여러 개여도 commit-msg hook 이 같은 경로를 본다.
# jq 가 없으면 기록하지 못한다. 그러면 commit 표시는 none 이 되고 enforce 의 gate 는 모든 commit 을 막는다.
command -v jq >/dev/null 2>&1 || { echo "hook: jq 가 없어서 검증 기록을 남기지 못합니다. jq 를 설치하세요." >&2; exit 0; }
INPUT=$(cat)
SESSION=$(printf '%s' "$INPUT" | jq -r '.session_id // empty' | tr -cd 'A-Za-z0-9_-')
EVENT=$(printf '%s' "$INPUT" | jq -r '.hook_event_name // empty')

# Skill 도구의 tool_input 은 hooks 문서의 도구 목록에 없다. skill 필드는 Claude Code 2.1.336 의 실행으로 확인했다.
# 버전이 바뀌어 이 필드의 이름이 달라지면 Claude 가 호출한 skill 이 기록되지 않는다. 그때는 hook 입력을 출력해서 필드를 다시 확인한다.
case "$EVENT" in
  UserPromptExpansion) NAME=$(printf '%s' "$INPUT" | jq -r '.command_name // empty') ;;
  PostToolUse) NAME=$(printf '%s' "$INPUT" | jq -r '.tool_input.skill // empty') ;;
  *) exit 0 ;;
esac

case "$NAME" in
  code-review) CHECK=code-review ;;
  verify | *:verify) CHECK=verify ;;
  *) exit 0 ;;
esac

[ -n "$SESSION" ] || exit 0

# 이 hook 의 실패가 Claude 의 작업을 막지 않게 한다. git 저장소가 아니면 기록할 곳이 없다.
COMMON=$(git -C "${CLAUDE_PROJECT_DIR:-.}" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || exit 0
DIR="$COMMON/claude-verification"
mkdir -p "$DIR" 2>/dev/null || exit 0
printf '%s\n' "$CHECK" >>"$DIR/session-$SESSION"
exit 0
