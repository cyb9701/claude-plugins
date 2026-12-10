#!/bin/bash
# check-contract-test.sh: scripts/check.sh 가 플레이북 1.1절의 계약을 지키는지 실행해서 확인한다.
#
# scripts/check.sh 는 프로젝트마다 에이전트가 새로 만든다. 만든 직후에는 아무도 실행해 보지 않은 파일이다.
# Claude Code hook 과 CI 는 check.sh 의 exit code 를 믿는다. check.sh 가 실패를 0 으로 돌려주면 모든 계층이 조용히 통과한다.
# 그래서 "만들었다"는 말 대신 이 스크립트의 출력으로 확인한다. 이 파일은 프로젝트마다 고치지 않는다.
#
# 사용법:
#   scripts/check-contract-test.sh
#       자동 검사. 모든 검사가 통과하는 상태(초록)에서 실행한다.
#       작업 트리가 깨끗하면(commit 한 뒤) --since 검사까지 실행한다. 깨끗하지 않으면 그 검사는 SKIP 이다.
#   scripts/check-contract-test.sh failing <작업> [파일]
#       실패 검사. 코드를 일부러 깨뜨린 뒤에 실행한다. check.sh 가 그 실패를 잡는지 확인한다.
#       <작업>은 lint, format-check, typecheck, test, build 중 하나다. [파일]은 깨뜨린 파일이다.
#       format-check 에 파일을 주면, 그 파일을 check.sh format 으로 고친 뒤에 format-check 이 통과하는지도 확인한다.
#       패키지 A 가 패키지 B 에 의존하면, B 만 바꿔서 A 의 테스트를 깨뜨리고 파일 없이 'failing test' 를 실행한다.
#       check.sh test --since HEAD 가 A 를 빠뜨리면 통과해 버리므로 여기서 FAIL 이 나온다. (계약 C9)
#       깨뜨린 내용은 commit 하지 않는다. 확인한 뒤에 되돌린다.
set -u

cd "$(dirname "$0")/.." || exit 1
ROOT=$(pwd -P)
CHECK="$ROOT/scripts/check.sh"

PASS=0
FAIL=0
SKIP=0

pass() { PASS=$((PASS + 1)); echo "PASS  $1"; }
fail() { FAIL=$((FAIL + 1)); echo "FAIL  $1"; }
skip() { SKIP=$((SKIP + 1)); echo "SKIP  $1"; }

# run <폴더> <인자...>: check.sh 를 그 폴더에서 실행하고 exit code 를 RC 에 넣는다. 출력은 LOG 에 모은다.
LOG=$(mktemp)
trap 'rm -f "$LOG" "$ROOT/.check-contract-tmp.zzz"' EXIT
run() {
  dir=$1
  shift
  (cd "$dir" && "$CHECK" "$@") >"$LOG" 2>&1
  RC=$?
}

# expect_zero / expect_fail / expect_usage <이름>: 직전 run 의 exit code 를 계약과 비교한다.
# 실패하면 check.sh 의 출력 끝부분을 보여 준다. 에이전트가 원인을 바로 볼 수 있게 한다.
show_log() { tail -n 15 "$LOG" | sed 's/^/        | /'; }
expect_zero() {
  if [ "$RC" -eq 0 ]; then pass "$1"; else fail "$1 (exit $RC, 0 이어야 함)"; show_log; fi
}
expect_fail() {
  if [ "$RC" -ne 0 ] && [ "$RC" -ne 64 ]; then pass "$1 (exit $RC)"; else fail "$1 (exit $RC, 0 과 64 가 아니어야 함)"; show_log; fi
}
expect_usage() {
  if [ "$RC" -eq 64 ]; then pass "$1"; else fail "$1 (exit $RC, 64 여야 함)"; show_log; fi
}

tree_state() {
  { git status --porcelain; git diff; } 2>/dev/null | git hash-object --stdin
}

if [ ! -x "$CHECK" ]; then
  echo "FAIL  C1 scripts/check.sh 가 없거나 실행 권한이 없습니다."
  exit 1
fi
if ! git rev-parse --git-dir >/dev/null 2>&1; then
  echo "FAIL  git 저장소가 아닙니다. 이 검사와 Stop hook 은 git 이 필요합니다."
  exit 1
fi

MODE=${1:-auto}

if [ "$MODE" = "failing" ]; then
  TASK=${2:-}
  FILE=${3:-}
  case "$TASK" in
    lint | format-check | typecheck | test | build) ;;
    *)
      echo "사용법: scripts/check-contract-test.sh failing <lint|format-check|typecheck|test|build> [파일]" >&2
      exit 64
      ;;
  esac
  echo "실패 검사: $TASK 를 일부러 깨뜨린 상태여야 합니다."
  if [ -n "$FILE" ]; then
    case "$TASK" in
      lint | test)
        run "$ROOT" "$TASK" "$FILE"
        expect_fail "C2·C5 check.sh $TASK <파일> 이 실패를 잡는다"
        ;;
    esac
  fi
  run "$ROOT" "$TASK" --since HEAD
  expect_fail "C2·C9 check.sh $TASK --since HEAD 가 실패를 잡는다"
  run "$ROOT" "$TASK"
  expect_fail "C2 check.sh $TASK (전체) 가 실패를 잡는다"
  # C7: format 은 파일을 고친다. format 이 어긋난 파일을 format 으로 고치면 format-check 이 통과해야 한다.
  # format-check 만 확인하면 "format 이 아무것도 고치지 않는" 스크립트를 놓친다. 그러면 편집 후 hook 이 일을 하지 않는다.
  if [ "$TASK" = "format-check" ] && [ -n "$FILE" ]; then
    run "$ROOT" format "$FILE"
    expect_zero "C7 check.sh format <파일> 이 exit 0 으로 끝난다"
    run "$ROOT" format-check
    expect_zero "C7 format 으로 고친 뒤에 check.sh format-check 이 통과한다"
    # C7 단계가 깨뜨린 파일을 고쳐 놓는다. 다시 실행하면 잡을 것이 없어서 통과해 버리고 check.sh 의 버그처럼 보인다.
    # 실제 세션(2026-12-10)이 이 때문에 한 번을 더 썼다. 그래서 끝에 알린다.
    echo "참고: C7 단계가 check.sh format 으로 이 파일을 이미 고쳤습니다: $FILE. 다시 실행하려면 그 파일의 format 을 다시 깨뜨리세요."
  fi
  echo
  echo "결과: PASS $PASS, FAIL $FAIL"
  echo "깨뜨린 내용을 되돌리세요."
  [ "$FAIL" -eq 0 ]
  exit $?
fi

if [ "$MODE" != "auto" ]; then
  echo "사용법: scripts/check-contract-test.sh [failing <작업> [파일]]" >&2
  exit 64
fi

echo "자동 검사: 모든 검사가 통과하는 상태(초록)여야 합니다."
BEFORE=$(tree_state)
CLEAN=0
[ -z "$(git status --porcelain)" ] && CLEAN=1

# C2: 사용법 오류는 64
run "$ROOT"
expect_usage "C2 작업 없이 부르면 exit 64"
run "$ROOT" no-such-task
expect_usage "C2 모르는 작업은 exit 64"

# C10: all 이 초록 상태에서 통과한다. 실패하면 어느 작업이 실패하는지 하나씩 실행해서 보여 준다.
run "$ROOT" all
if [ "$RC" -eq 0 ]; then
  pass "C10 check.sh all 이 통과한다"
else
  fail "C10 check.sh all 이 실패한다 (exit $RC). 초록 상태에서 다시 실행하세요."
  show_log
  for t in format-check lint typecheck test build; do
    run "$ROOT" "$t"
    expect_zero "      check.sh $t"
  done
fi

# C1: 어느 폴더에서 불러도 같다. 저장소 밖의 폴더에서 부른다.
OUTSIDE=$(mktemp -d)
run "$OUTSIDE" lint
expect_zero "C1 저장소 밖의 폴더에서 불러도 lint 가 통과한다"

# C6: 검사할 수 없는 파일은 건너뛰고 0
echo "x" > "$ROOT/.check-contract-tmp.zzz"
for t in lint format test; do
  run "$ROOT" "$t" "$ROOT/.check-contract-tmp.zzz"
  expect_zero "C6 check.sh $t <모르는 확장자의 파일> 은 exit 0"
done
rm -f "$ROOT/.check-contract-tmp.zzz"
run "$ROOT" lint "$ROOT/no/such/file.ts"
expect_zero "C6 check.sh lint <없는 파일> 은 exit 0"
echo "x" > "$OUTSIDE/outside.ts"
run "$ROOT" lint "$OUTSIDE/outside.ts"
expect_zero "C6 check.sh lint <저장소 밖의 파일> 은 exit 0"
rm -rf "$OUTSIDE"

# C9: --since
run "$ROOT" lint --since no-such-ref-for-contract-test
expect_zero "C9 풀 수 없는 ref 는 전체 검사와 같다 (lint 통과)"
if [ "$CLEAN" -eq 1 ]; then
  run "$ROOT" all --since HEAD
  expect_zero "C9 바뀐 파일이 없으면 check.sh all --since HEAD 는 exit 0"
else
  skip "C9 check.sh all --since HEAD (작업 트리가 깨끗하지 않습니다. commit 한 뒤에 다시 실행하세요.)"
fi

# C8: 검사는 소스 파일을 바꾸지 않는다.
if [ "$BEFORE" = "$(tree_state)" ]; then
  pass "C8 검사가 작업 트리를 바꾸지 않았다"
else
  fail "C8 검사가 작업 트리를 바꿨다. git status 로 확인하세요."
  git status --short | sed 's/^/        | /'
fi

echo
echo "결과: PASS $PASS, FAIL $FAIL, SKIP $SKIP"
if [ "$FAIL" -eq 0 ]; then
  echo "다음: 패키지마다 lint 와 test 를 일부러 깨뜨리고 'failing' 모드를 실행하세요."
fi
[ "$FAIL" -eq 0 ]
