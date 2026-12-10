#!/bin/sh
# check.sh 의 참고 구현: 패키지가 하나인 프로젝트용.
#
# 이 파일은 플레이북 1.1절의 계약을 지키는 가장 작은 예시다.
# 프로젝트의 scripts/check.sh 는 그 프로젝트의 에이전트가 계약을 보고 만든다.
# 패키지가 하나인 프로젝트는 이 파일을 scripts/check.sh 로 복사하고 "프로젝트 설정" 블록만 고쳐도 된다.
# 모노레포는 이 파일로 계약을 지키지 못한다. 파일이 속한 패키지를 찾는 부분이 없기 때문이다.
#
# 사용법: scripts/check.sh <lint|format|format-check|typecheck|test|build|all> [--since <git ref>] [파일...]
set -u

# ── 프로젝트 설정: 이 블록만 고친다 ─────────────────────────────────────────
# 프로젝트에 없는 검사는 빈 문자열("")로 둔다. 빈 검사는 건너뛰고 성공으로 끝난다. (계약 C4)
# *_FILE_CMD 는 뒤에 파일 경로가 붙는다. 비워 두면 파일을 줘도 전체를 검사한다.
LINT_CMD="npm run lint --silent"
LINT_FILE_CMD="npx eslint"
FORMAT_CMD="npx prettier --write ."
FORMAT_FILE_CMD="npx prettier --write"
FORMAT_CHECK_CMD="npx prettier --check ."
TYPECHECK_CMD="npx tsc --noEmit"
TEST_CMD="npm test --silent"
TEST_FILE_CMD="npx vitest run"
BUILD_CMD="npm run build"
# 파일을 하나씩 검사할 때 받을 확장자다. 공백으로 나눈다. 비워 두면 모든 파일을 받는다.
# Claude 가 README.md 를 고쳤을 때 linter 가 "모르는 파일"이라고 실패하는 것을 막는다. (계약 C6)
FILE_EXTENSIONS="ts tsx js jsx"
# ────────────────────────────────────────────────────────────────────────────

usage() {
  echo "사용법: scripts/check.sh <lint|format|format-check|typecheck|test|build|all> [--since <git ref>] [파일...]" >&2
  exit 64
}

# hook 과 CI 는 서로 다른 폴더에서 이 스크립트를 부른다.
# 명령이 항상 같은 곳에서 실행되도록 저장소 루트(이 파일의 상위 폴더)로 옮긴다. (계약 C1)
cd "$(dirname "$0")/.." || exit 1
ROOT=$(pwd -P)

task=${1:-}
[ -n "$task" ] || usage
shift

# 남은 인자에서 --since 를 꺼낸다. 나머지는 파일이다.
# sh 에는 배열이 없다. 그래서 인자를 한 번 돌면서 파일만 "$@" 뒤에 다시 붙인다.
SINCE=""
HAS_SINCE=0
count=$#
while [ "$count" -gt 0 ]; do
  arg=$1
  shift
  count=$((count - 1))
  if [ "$arg" = "--since" ]; then
    [ "$count" -gt 0 ] || usage
    SINCE=$1
    HAS_SINCE=1
    shift
    count=$((count - 1))
  else
    set -- "$@" "$arg"
  fi
done

# nothing_changed: --since 를 받았고 그 ref 이후로 바뀐 파일이 없으면 성공한다. (계약 C9)
# 패키지가 하나라서 "바뀐 패키지만 검사"는 "바뀐 것이 있으면 전체 검사"와 같다.
# ref 를 풀 수 없으면 실패를 돌려준다. 그러면 전체를 검사한다. 검사를 빼먹는 것보다 더 하는 쪽이 안전하다.
nothing_changed() {
  [ "$HAS_SINCE" -eq 1 ] || return 1
  git rev-parse -q --verify "$SINCE^{commit}" >/dev/null 2>&1 || return 1
  [ -z "$(git diff --name-only "$SINCE" 2>/dev/null)" ] &&
    [ -z "$(git ls-files --others --exclude-standard 2>/dev/null)" ]
}

# is_target <파일>: 검사할 파일이면 성공한다. (계약 C6)
# 없는 파일, 저장소 밖의 파일, 대상 확장자가 아닌 파일은 검사하지 않는다.
is_target() {
  [ -f "$1" ] || return 1
  dir=$(cd "$(dirname "$1")" 2>/dev/null && pwd -P) || return 1
  case "$dir/" in
    "$ROOT"/*) ;;
    *) return 1 ;;
  esac
  [ -z "$FILE_EXTENSIONS" ] && return 0
  for ext in $FILE_EXTENSIONS; do
    case "$1" in *."$ext") return 0 ;; esac
  done
  return 1
}

# run_cmd <이름> <명령> [파일...]
run_cmd() {
  name=$1
  cmd=$2
  shift 2
  if [ -z "$cmd" ]; then
    echo "check.sh: $name 검사가 이 프로젝트에 없어서 건너뜁니다." >&2
    return 0
  fi
  # 파일 경로를 "$@" 로 넘긴다. 명령 문자열에 직접 붙이면 공백이 있는 경로가 깨진다.
  sh -c "$cmd \"\$@\"" check "$@"
  status=$?
  # 도구도 64 로 끝날 수 있다. 예: dart 는 사용법 오류에 64 를 돌려준다(실제 프로젝트, 2026-12-10).
  # 64 는 check.sh 자신의 사용법 오류에만 쓴다(계약 C2). 그대로 넘기면 hook 과 계약 검사가 검사의 실패를 사용법 오류로 읽는다.
  # 그래서 1 로 바꾼다. run_scoped 와 all 도 이 함수의 값을 돌려주므로 여기서 한 번만 바꾼다.
  if [ "$status" -eq 64 ]; then
    return 1
  fi
  return "$status"
}

# run_scoped <이름> <전체 명령> <파일용 명령> [파일...]
# 파일을 받지 않았으면 전체를 검사한다.
# 파일을 받았으면 검사할 파일만 남긴다. 남은 파일이 없으면 검사하지 않고 성공으로 끝난다.
run_scoped() {
  name=$1
  whole=$2
  per_file=$3
  shift 3
  if [ $# -eq 0 ]; then
    run_cmd "$name" "$whole"
    return
  fi
  count=$#
  while [ "$count" -gt 0 ]; do
    f=$1
    shift
    count=$((count - 1))
    if is_target "$f"; then
      set -- "$@" "$f"
    fi
  done
  if [ $# -eq 0 ]; then
    return 0
  fi
  if [ -n "$per_file" ]; then
    run_cmd "$name" "$per_file" "$@"
  else
    run_cmd "$name" "$whole"
  fi
}

# 모르는 작업은 --since 판단보다 먼저 거른다. 바뀐 것이 없을 때도 사용법 오류는 64 로 끝나야 한다. (계약 C2)
case "$task" in
  lint | format | format-check | typecheck | test | build | all) ;;
  *) usage ;;
esac

# 파일을 받지 않았고 --since 이후로 바뀐 것이 없으면 검사할 것이 없다.
if [ $# -eq 0 ] && nothing_changed; then
  exit 0
fi

case "$task" in
  lint)         run_scoped lint "$LINT_CMD" "$LINT_FILE_CMD" "$@" ;;
  format)       run_scoped format "$FORMAT_CMD" "$FORMAT_FILE_CMD" "$@" ;;
  format-check) run_cmd format-check "$FORMAT_CHECK_CMD" ;;
  typecheck)    run_cmd typecheck "$TYPECHECK_CMD" ;;
  test)         run_scoped test "$TEST_CMD" "$TEST_FILE_CMD" "$@" ;;
  build)        run_cmd build "$BUILD_CMD" ;;
  all)
    run_cmd format-check "$FORMAT_CHECK_CMD" &&
      run_cmd lint "$LINT_CMD" &&
      run_cmd typecheck "$TYPECHECK_CMD" &&
      run_cmd test "$TEST_CMD" &&
      run_cmd build "$BUILD_CMD"
    ;;
esac
