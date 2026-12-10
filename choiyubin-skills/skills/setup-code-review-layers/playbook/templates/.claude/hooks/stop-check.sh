#!/bin/bash
# stop-check.sh: Claude 가 턴을 끝내려 할 때 이번 턴에 바뀐 파일에 format 과 lint 를 실행하고,
# 이어서 타입 검사와 테스트를 실행한다.
# 실패하면 JSON(decision: "block")으로 실패 내용을 Claude 에게 돌려준다. Claude 는 고친 뒤에 다시 턴을 끝내려 한다.
#
# 사용법 (.claude/settings.json 이 부른다):
#   stop-check.sh snapshot   UserPromptSubmit hook. 턴이 시작할 때의 작업 트리 상태를 기록한다.
#   stop-check.sh check      Stop hook. 이번 턴에 작업 트리가 바뀌었을 때만 검사한다.
#
# 한 턴에 MAX_BLOCKS 번까지만 막는 이유:
#   공식 모범 사례의 한 줄 hook(`검사 || exit 2`)은 통과할 때까지 막는다.
#   Claude 가 "요청 범위 밖의 기존 버그"라고 판단해서 고치지 않으면 hook 의 조건은 풀리지 않는다.
#   실제 실행에서 hook 이 10번 넘게 막았고, Claude Code 가 턴을 강제로 끝내서 최종 답변이 비었다.
#   Claude Code 의 상한(기본 8번 연속)은 Claude 가 도구를 호출하면 다시 세기 때문에 총 횟수를 정하지 못한다.
#   그래서 이 스크립트가 횟수를 직접 센다. 상한을 넘으면 exit 0 으로 통과시킨다.
#   그러면 턴이 정상으로 끝나고 Claude 의 마지막 답변(고치지 않은 이유)이 남는다.
#   공식 문서는 풀리지 않는 조건에서 계속 막지 않도록 stop_hook_active 를 확인하라고 쓴다.
#
# 막은 뒤에 Claude 가 아무것도 바꾸지 않았으면 다시 막지 않는 이유:
#   Claude 가 "고치지 않겠다"고 답한 것이다. 같은 실패를 다시 돌려줘도 같은 답이 온다.
#   실제 실행에서 Claude 는 같은 답변을 3번 반복했다. 사용량만 썼다.
#
# 턴이 시작할 때의 상태를 기록하는 이유:
#   상태를 비교하지 않으면 질문만 한 턴에서도 검사가 돈다.
#   그러면 내가 작업하던 테스트가 깨져 있을 때, Claude 가 질문에 답하지 않고 그 테스트를 고치기 시작한다.
#
# 턴 끝에 format 과 lint 를 다시 실행하는 이유:
#   post-edit.sh 는 Edit 도구와 Write 도구의 편집에만 실행된다.
#   Claude 는 Bash 명령(sed, cat >>, heredoc)으로도 파일을 고친다. 실제 Desktop 세션에서 그렇게 고쳤다.
#   그 편집에는 format 과 lint 가 실행되지 않는다. 그래서 턴 끝에 이번 턴에 바뀐 파일을 모아 한 번 더 실행한다.
#
# 턴이 시작할 때 고쳐져 있던 파일의 hash 를 기록하는 이유:
#   턴 전부터 내가 고치던 파일은 Claude 의 변경이 아니다. hook 이 그 파일을 format 하면 내 작업이 바뀐다.
#   턴이 시작할 때와 내용이 같은 파일은 format 과 lint 대상에서 뺀다.
MAX_BLOCKS=3

# jq 가 없으면 hook 입력을 읽지 못한다. stop_hook_active 를 읽지 못해서 막은 횟수가 매번 0 으로 돌아가고, 턴을 끝없이 막는다.
# 그래서 검사하지 않고 통과시킨다. 경고는 stderr 로 남긴다.
command -v jq >/dev/null 2>&1 || { echo "hook: jq 가 없어서 건너뜁니다. jq 를 설치하세요." >&2; exit 0; }

MODE=${1:-check}
INPUT=$(cat)
SESSION=$(printf '%s' "$INPUT" | jq -r '.session_id // "nosession"')
STATE_FILE="${TMPDIR:-/tmp}/claude-stop-check-$SESSION"
COUNT_FILE="$STATE_FILE.blocks"
LAST_BLOCK_FILE="$STATE_FILE.lastblock"
HEAD_FILE="$STATE_FILE.head"
FILES_FILE="$STATE_FILE.files"

cd "$CLAUDE_PROJECT_DIR" || exit 0

# CLAUDE_PROJECT_DIR 은 세션이 시작한 폴더에 머문다. 세션 도중에 worktree 로 옮기거나 데스크톱 앱이 worktree 를 쓰면
# Claude 가 고치는 파일은 다른 작업 트리에 있다. 공식 문서는 그때 hook 입력의 cwd 를 읽으라고 쓴다.
# cwd 가 같은 저장소의 다른 작업 트리일 때만 그쪽으로 옮긴다. 다른 저장소나 submodule 로 cd 한 것은 따라가지 않는다.
common_dir() { git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null; }
CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // empty')
if [ -n "$CWD" ] && [ -d "$CWD" ]; then
  TOP=$(git -C "$CWD" rev-parse --show-toplevel 2>/dev/null)
  if [ -n "$TOP" ] && [ "$TOP" != "$(git rev-parse --show-toplevel 2>/dev/null)" ] &&
    [ "$(common_dir "$CWD")" = "$(common_dir .)" ] && [ -x "$TOP/scripts/check.sh" ]; then
    cd "$TOP" || exit 0
  fi
fi

# 작업 트리의 상태를 한 줄의 hash 로 만든다.
# HEAD 를 넣는다: Claude 가 턴 안에서 commit 하면 작업 트리는 깨끗해도 상태가 바뀐 것으로 본다.
# git diff 를 넣는다: 이미 고친 파일을 또 고친 것을 잡는다.
# untracked 파일은 git diff 에 나오지 않는다. 그래서 내용의 hash 를 따로 넣는다.
tree_state() {
  {
    git rev-parse HEAD 2>/dev/null
    git status --porcelain 2>/dev/null
    git diff HEAD 2>/dev/null
    git -c core.quotePath=false ls-files --others --exclude-standard 2>/dev/null | git hash-object --stdin-paths 2>/dev/null
  } | git hash-object --stdin 2>/dev/null
}

# dirty_files <commit>: 그 commit 과 다른 파일과 untracked 파일을 "hash<TAB>경로" 줄로 출력한다. 지워진 파일은 뺀다.
# commit 이 비어 있으면 untracked 파일만 본다.
# git hash-object 를 파일마다 부르면 파일이 수백 개일 때 느리다. --stdin-paths 로 한 번만 부른다.
# core.quotePath=false: git 은 한글 경로를 따옴표로 감싸 출력한다. 그 경로는 [ -f ] 검사와 hash-object 에서 빠진다.
dirty_files() {
  {
    if [ -n "$1" ]; then git -c core.quotePath=false diff --name-only --relative "$1" 2>/dev/null; fi
    git -c core.quotePath=false ls-files --others --exclude-standard 2>/dev/null
  } | sort -u | while IFS= read -r f; do
    if [ -f "$f" ]; then printf '%s\n' "$f"; fi
  done > "$STATE_FILE.paths"
  git hash-object --stdin-paths < "$STATE_FILE.paths" 2>/dev/null | paste - "$STATE_FILE.paths"
  rm -f "$STATE_FILE.paths"
}

case "$MODE" in
  snapshot)
    tree_state > "$STATE_FILE"
    dirty_files "$(git rev-parse -q --verify HEAD 2>/dev/null)" > "$FILES_FILE"
    # 턴이 시작할 때의 commit 을 기록한다. check 가 "이 commit 이후로 바뀐 패키지만" 검사하는 데 쓴다.
    # commit 이 하나도 없는 저장소에서는 빈 파일이 된다.
    git rev-parse -q --verify HEAD > "$HEAD_FILE" 2>/dev/null
    echo 0 > "$COUNT_FILE"
    rm -f "$LAST_BLOCK_FILE"
    exit 0
    ;;
  check)
    # stop_hook_active 는 Stop hook 이 막아서 이어진 턴에서 true 다.
    # false 이면 이번 턴의 첫 번째 종료 시도다. 막은 횟수를 0 으로 되돌린다.
    if [ "$(printf '%s' "$INPUT" | jq -r '.stop_hook_active // false')" != "true" ]; then
      echo 0 > "$COUNT_FILE"
      rm -f "$LAST_BLOCK_FILE"
    fi

    NOW=$(tree_state)

    # 이번 턴에 바뀐 것이 없으면 검사하지 않는다. 기록이 없으면(hook 을 턴 중간에 설치한 경우) 검사한다.
    if [ -f "$STATE_FILE" ] && [ "$(cat "$STATE_FILE")" = "$NOW" ]; then
      exit 0
    fi

    # 마지막으로 막은 뒤에 바뀐 것이 없으면 검사 결과도 같다. 검사를 다시 돌리지 않고 통과시킨다.
    if [ -f "$LAST_BLOCK_FILE" ] && [ "$(cat "$LAST_BLOCK_FILE")" = "$NOW" ]; then
      jq -n --arg m "stop-check: 검사가 실패한 채로 턴이 끝났습니다. Claude 가 실패를 받은 뒤에 파일을 바꾸지 않았습니다." '{systemMessage: $m}'
      exit 0
    fi

    # --since 는 check.sh 의 계약에 있는 옵션이다. 그 commit 이후로 바뀐 파일이 있는 패키지와 그 패키지에 의존하는 패키지만 검사한다.
    # 모노레포에서 웹 파일 하나를 고쳤을 때 모든 패키지의 테스트가 도는 것을 막는다.
    # 기록한 commit 이 없으면 옵션 없이 전체를 검사한다.
    SINCE=()
    BASE=$(cat "$HEAD_FILE" 2>/dev/null)
    if [ -n "$BASE" ]; then
      SINCE=(--since "$BASE")
    fi

    # 이번 턴에 바뀐 파일: 턴이 시작할 때의 commit 과 다른 파일 가운데, 턴이 시작할 때의 기록과 내용이 다른 파일이다.
    # 기록 파일이 없으면(hook 을 턴 중간에 설치한 경우) 빈 기록으로 본다.
    # check.sh 는 저장소 루트 기준의 경로를 받는다. 폴더가 달라도 맞도록 절대 경로로 넘긴다.
    [ -f "$FILES_FILE" ] || : > "$FILES_FILE"
    CHANGED=()
    while IFS= read -r line; do
      [ -n "$line" ] && CHANGED+=("$PWD/${line#*	}")
    done < <(dirty_files "$BASE" | grep -Fxv -f "$FILES_FILE")

    # format 은 파일을 고친다. lint 는 format 뒤에 실행한다. post-edit.sh 와 같은 순서다.
    # lint 가 실패해도 타입 검사와 테스트를 실행한다. 실패를 한 번에 모두 돌려줘야 막는 횟수가 줄어든다.
    OUTPUT=$({
      if [ ${#CHANGED[@]} -gt 0 ]; then
        scripts/check.sh format "${CHANGED[@]}" && scripts/check.sh lint "${CHANGED[@]}" || echo "stop-check: format 이나 lint 가 실패했습니다." >&3
      fi
      { scripts/check.sh typecheck "${SINCE[@]}" && scripts/check.sh test "${SINCE[@]}"; } || echo "stop-check: 타입 검사나 테스트가 실패했습니다." >&3
    } 3>"$STATE_FILE.failed" 2>&1)
    if [ ! -s "$STATE_FILE.failed" ]; then
      rm -f "$STATE_FILE.failed"
      exit 0
    fi
    REASONS=$(cat "$STATE_FILE.failed")
    rm -f "$STATE_FILE.failed"

    # format 이 파일을 고쳤을 수 있다. "막은 뒤에 바뀐 것이 없다"는 판단은 format 뒤의 상태와 비교해야 한다.
    NOW=$(tree_state)

    COUNT=$(($(cat "$COUNT_FILE" 2>/dev/null || echo 0) + 1))
    echo "$COUNT" > "$COUNT_FILE"

    if [ "$COUNT" -gt "$MAX_BLOCKS" ]; then
      # 상한을 넘었다. 통과시키고, 검사가 실패한 채로 끝났다는 것을 사용자 화면에 알린다.
      jq -n --arg m "stop-check: 검사가 실패한 채로 턴이 끝났습니다. $MAX_BLOCKS 번 막았지만 통과하지 못했습니다." '{systemMessage: $m}'
      exit 0
    fi

    printf '%s\n' "$NOW" > "$LAST_BLOCK_FILE"

    # exit 2 와 stderr 로 막지 않고 JSON 으로 막는 이유:
    #   Stop hook 의 stdout 이 비어 있고 stderr 에 "No such file" 이나 "can't open" 이 있으면, Claude Code 는 hook 파일이 없는 것으로 보고 막지 않는다.
    #   없는 파일을 여는 테스트(ENOENT)의 출력이 바로 그 문구다. 실제 실행에서 테스트가 실패했는데 턴이 끝났다. 공식 문서는 이때 이 JSON 을 쓰라고 쓴다.
    # 출력이 길면 Claude 의 context 를 많이 쓴다. 실패 내용은 보통 끝에 있어서 마지막 200줄만 보낸다.
    REASON=$({
      printf '%s\n' "$OUTPUT" | tail -n 200
      echo
      printf '%s\n' "$REASONS"
      echo "(차단 $COUNT/$MAX_BLOCKS)"
      echo "이번 턴의 변경이 원인이면 고치세요."
      echo "이번 턴의 변경과 관계없는 기존 실패이면 고치지 마세요. 최종 답변에 그 사실과 근거를 쓰세요."
    })
    # 값을 stdin 으로 넘긴다. 명령줄 인자로 넘기면 아주 긴 출력에서 jq 가 실패한다.
    # JSON 을 만들지 못하면 exit 2 로 막는다. 검사가 실패했는데 조용히 통과하지 않게 한다.
    printf '%s\n' "$REASON" | jq -Rs '{decision: "block", reason: .}' && exit 0
    printf '%s\n' "$REASON" >&2
    exit 2
    ;;
  *)
    echo "stop-check.sh: 모르는 모드입니다: $MODE" >&2
    exit 0
    ;;
esac
