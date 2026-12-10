#!/bin/bash
# PostToolUse hook (Edit|Write): Claude 가 편집한 파일 하나에 format 을 적용하고 lint 한다.
#
# CLAUDE.md 의 지침은 Claude 가 따르지 않을 수 있다. hook 은 매번 실행된다.
# 편집한 파일만 검사한다. 프로젝트 전체를 검사하면 큰 프로젝트에서 편집마다 기다리기 때문이다.
# 이 hook 은 편집을 막지 못한다. 편집은 이미 끝났다. exit 2 로 오류를 Claude 에게 돌려주면 Claude 가 고친다.
# jq 가 없으면 hook 입력을 읽지 못한다. 편집한 파일을 알 수 없다.
# 그래서 검사하지 않는다. 경고는 stderr 로 남긴다.
command -v jq >/dev/null 2>&1 || { echo "hook: jq 가 없어서 건너뜁니다. jq 를 설치하세요." >&2; exit 0; }
INPUT=$(cat)
FILE=$(printf '%s' "$INPUT" | jq -r '.tool_input.file_path // empty')

# 경로가 없거나 파일이 없으면(지운 파일) 검사할 것이 없다.
[ -n "$FILE" ] && [ -f "$FILE" ] || exit 0

cd "$CLAUDE_PROJECT_DIR" || exit 0

# CLAUDE_PROJECT_DIR 은 세션이 시작한 폴더에 머문다. 세션 도중에 worktree 로 옮기면 편집한 파일은 다른 작업 트리에 있다.
# 파일이 같은 저장소의 다른 작업 트리에 있으면 그 작업 트리의 check.sh 로 검사한다.
common_dir() { git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null; }
DIR=$(dirname "$FILE")
TOP=$(git -C "$DIR" rev-parse --show-toplevel 2>/dev/null)
if [ -n "$TOP" ] && [ "$TOP" != "$(git rev-parse --show-toplevel 2>/dev/null)" ] &&
  [ "$(common_dir "$DIR")" = "$(common_dir .)" ] && [ -x "$TOP/scripts/check.sh" ]; then
  cd "$TOP" || exit 0
  FILE="$TOP/$(git -C "$DIR" rev-parse --show-prefix)$(basename "$FILE")"
else
  # 프로젝트 밖의 파일(예: ~/.claude 아래의 메모리 파일)은 이 프로젝트의 규칙으로 검사하지 않는다.
  case "$FILE" in
    "$CLAUDE_PROJECT_DIR"/*) ;;
    *) exit 0 ;;
  esac
fi

# exit 2 일 때만 stderr 가 Claude 에게 간다. exit 1 은 가지 않는다. 그래서 출력을 stderr 로 보내고 exit 2 로 끝낸다.
# format 이 먼저다. format 이 고칠 수 있는 문제를 lint 가 다시 보고하지 않게 한다.
scripts/check.sh format "$FILE" 1>&2 && scripts/check.sh lint "$FILE" 1>&2 || exit 2
