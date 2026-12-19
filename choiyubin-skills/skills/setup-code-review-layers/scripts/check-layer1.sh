#!/bin/bash
# check-layer1.sh: 계층 1 의 "새 세션에서 확인할 것"(6.4 의 4, 6, 7, 8, 9번)을 claude -p 세션으로 실행한다.
#
# 이 확인은 verify skill, hook, CLAUDE.md 를 처음부터 읽은 세션이 있어야 한다(1.3 의 설정 절차 6번).
# 사용자가 새 세션을 열고 모델을 바꾸는 대신, 이 스크립트가 새 claude -p 세션을 연다.
# 플레이북의 테스트도 claude -p, auto mode, sonnet 으로 실행했다(테스트 기록). --model 은 그 세션에만 적용되어
# 사용자의 기본 모델을 바꾸지 않는다. push 전 리뷰의 표준 모델은 Sonnet 이다(D1-21).
#
# 사용법 (깨끗한 작업 트리에서. HEAD 가 origin 의 default branch 와 같은 commit 일 때. 설정 PR 이 merge 된 뒤에):
#   HEAD 는 default branch 이거나, default branch 가 다른 worktree 에 checkout 되어 있으면 origin/<default> 의 detached HEAD 다.
#   check-layer1.sh --lint "<lint 규칙을 어기는 편집 요청>" --change "<출력이 바뀌는 작은 변경 요청>" [--keep-branch]
#   check-layer1.sh --no-lint --change "..."   lint 가 없는 프로젝트. 4번을 건너뛴다(SKIP).
# 하는 일:
#   1. 확인용 브랜치 chore/layer1-check 를 만든다.
#   2. 세션 1: lint 를 어기는 편집 → 편집 직후 hook 이 오류를 돌려주는지 본다(4번). 편집은 되돌린다.
#   3. 세션 2: 작은 변경 + commit → commit 에 Verification: verify 가 붙는지 본다(6, 9번).
#   4. 세션 3: "PR 준비해" → push 전 절차의 보고와 Followed REVIEW.md 줄을 본다(7, 8번). push 는 하지 않는다.
#   5. 세션이 남긴 변경을 stash 하고 시작한 곳(브랜치나 detached commit)으로 돌아온 뒤 확인용 브랜치를 지운다(--keep-branch 면 남긴다).
#      돌아가지 못하면 브랜치와 작업 트리를 그대로 두고 알린다. Ctrl-C 나 종료 신호를 받아도 이 단계를 실행한다.
# 세션의 전체 기록(stream-json)은 .git/claude-layer1-check/ 에 남긴다. 세션의 오류 출력은 <이름>.err 에 남긴다.
# 종료 코드: 0 자동 판정이 모두 통과, 1 실패한 판정이나 정리 실패가 있음, 64 사용법 오류, 130 중단됨
# 세션을 시작한 뒤에는 마지막 줄이 "결과: PASS <n>, FAIL <n>, SKIP <n>, 정리 <성공|실패>" 다. 출력을 파이프(| tail)로 넘기면 종료 코드가 파이프의
# 마지막 명령의 것으로 바뀐다. 실제 실행에서 이 스크립트를 '| tail -40' 으로 실행해 exit 1 이 0 으로 보였다. 그래서 판정을 마지막 줄에도 쓴다.
set -u

LINT=""; CHANGE=""; KEEP=0; MODEL=sonnet; NOLINT=0
usage() { echo "사용법: check-layer1.sh (--lint \"...\" | --no-lint) --change \"...\" [--keep-branch] [--model <모델>]" >&2; exit 64; }
# 값이 필요한 옵션이 마지막 인자이면 shift 2 가 실패하고 반복이 끝나지 않는다. 값이 없으면 사용법 오류로 끝낸다.
need() { [ $# -ge 2 ] && [ -n "$2" ] || { echo "check-layer1.sh: $1 에 값이 없습니다." >&2; usage; }; }
while [ $# -gt 0 ]; do
  case "$1" in
    --lint) need "$@"; LINT=$2; shift 2 ;;
    --no-lint) NOLINT=1; shift ;;
    --change) need "$@"; CHANGE=$2; shift 2 ;;
    --keep-branch) KEEP=1; shift ;;
    --model) need "$@"; MODEL=$2; shift 2 ;;
    *) echo "check-layer1.sh: 모르는 인자: $1" >&2; usage ;;
  esac
done
[ -n "$CHANGE" ] || usage
if [ "$NOLINT" -eq 1 ]; then [ -z "$LINT" ] || usage; else [ -n "$LINT" ] || usage; fi

ROOT=$(git rev-parse --show-toplevel) || exit 1
cd "$ROOT" || exit 1
DEF=$(git symbolic-ref -q --short refs/remotes/origin/HEAD | sed 's#^origin/##')
[ -n "$DEF" ] || { echo "origin/HEAD 가 없습니다. 6.4 의 1번을 먼저 실행하세요." >&2; exit 1; }
# 시작한 곳: 브랜치 이름, 없으면(detached) commit. cleanup 이 이곳으로 돌아간다.
# default branch 로 돌아가지 않는 이유: default branch 가 다른 worktree 에 checkout 되어 있으면 git switch 가 실패한다(실제 실행).
ORIG=$(git symbolic-ref -q --short HEAD)
[ -z "$(git status --porcelain)" ] || { echo "작업 트리가 깨끗하지 않습니다. 변경을 commit 하거나 stash 한 뒤에 다시 실행하세요." >&2; exit 1; }
git fetch -q origin "$DEF" || { echo "git fetch 가 실패했습니다. 낡은 origin/$DEF 와 비교하지 않도록 멈춥니다." >&2; exit 1; }
[ "$(git rev-parse HEAD)" = "$(git rev-parse "origin/$DEF")" ] || { echo "HEAD 가 origin/$DEF 와 다릅니다. 설정 PR 이 merge 된 뒤에 'git switch $DEF && git pull --ff-only'(다른 worktree 가 $DEF 를 쓰면 'git switch --detach origin/$DEF')를 실행하고 다시 실행하세요. REVIEW.md 는 원격의 default branch 에서 읽습니다(1.5)." >&2; exit 1; }

OUT="$(git rev-parse --git-common-dir)/claude-layer1-check"
mkdir -p "$OUT"
BR=chore/layer1-check
if git show-ref -q --verify "refs/heads/$BR"; then
  echo "확인용 브랜치 $BR 가 남아 있습니다(--keep-branch 나 정리 실패). 필요한 commit 이 없으면 'git branch -D $BR' 로 지우고 다시 실행하세요." >&2
  exit 1
fi
git switch -q -c "$BR" || exit 1
START=$(git rev-parse HEAD)
FAIL=0
STASHED=0
NPASS=0; NFAIL=0; NSKIP=0; CLEAN=성공

# stash_leftover <설명>: 세션이 commit 하지 않은 변경을 stash 한다. 시작한 곳으로 가져가지 않기 위해서다.
stash_leftover() {
  [ -n "$(git status --porcelain)" ] || return 0
  if git stash push -q -u -m "layer1-check-leftover: $1"; then
    STASHED=$((STASHED + 1)); echo "$1 이 남긴 변경을 stash 했습니다."
  else
    echo "$1 이 남긴 변경을 stash 하지 못했습니다." >&2; FAIL=1; CLEAN=실패
  fi
}
# cleanup: 시작한 곳으로 돌아가고 확인용 브랜치를 지운다. 실패하면 상태를 그대로 두고 알린다.
cleanup() {
  trap - INT TERM
  stash_leftover "${1:-마지막 세션}"
  if [ -n "$ORIG" ]; then back=(git switch -q "$ORIG"); else back=(git switch -q --detach "$START"); fi
  if ! "${back[@]}" 2>"$OUT/switch.err"; then
    echo "시작한 곳(${ORIG:-$START})으로 돌아가지 못했습니다: $(tr '\n' ' ' <"$OUT/switch.err")" >&2
    echo "확인용 브랜치 $BR 와 작업 트리를 그대로 두었습니다. git status 로 확인하세요." >&2
    FAIL=1; CLEAN=실패; return
  fi
  if [ "$KEEP" -eq 1 ]; then
    echo "확인용 브랜치 $BR 를 남겼습니다."
  elif git branch -q -D "$BR"; then
    echo "확인용 브랜치 $BR 를 지웠습니다."
  else
    echo "확인용 브랜치 $BR 를 지우지 못했습니다." >&2; FAIL=1; CLEAN=실패
  fi
  [ "$STASHED" -eq 0 ] || echo "stash 에 남긴 변경 ${STASHED}개: git stash list 의 'layer1-check-leftover'. 확인한 뒤 git stash drop 으로 지우세요."
}
trap 'echo "중단했습니다. 정리합니다." >&2; cleanup "중단한 세션"; exit 130' INT TERM

run() { # run <이름> <요청>: 새 claude -p 세션을 열고 전체 기록을 남긴다.
  claude -p "$2" --model "$MODEL" --permission-mode auto --output-format stream-json --verbose >"$OUT/$1.jsonl" 2>"$OUT/$1.err"
  local rc=$?
  jq -r 'select(.type == "result") | .result // empty' "$OUT/$1.jsonl" >"$OUT/$1.result.md" 2>/dev/null
  # claude 가 시작하지 못하면 결과 파일이 비고 원인은 .err 에만 남는다. 판정의 FAIL 만으로는 원인을 알 수 없어서 함께 보여 준다.
  if [ "$rc" -ne 0 ]; then
    echo "주의: 세션 $1 의 claude 가 exit $rc 로 끝났습니다. $OUT/$1.err 의 마지막 줄: $(tail -n 3 "$OUT/$1.err" | tr '\n' ' ')" >&2
  fi
  # auto 모드를 쓸 수 없는 세션은 오류 없이 Manual 모드로 시작하고, -p 에서는 승인이 필요한 도구 호출을 거부한다(문서: permission-modes).
  # 그래서 exit 코드로는 알 수 없다. 결과의 permission_denials 로 알린다(SKILL.md 의 "계층 1 확인"이 다른 방법을 정한다).
  local denied
  denied=$(jq -r 'select(.type == "result") | (.permission_denials // []) | length' "$OUT/$1.jsonl" 2>/dev/null | tail -n 1)
  if [ -n "$denied" ] && [ "$denied" -gt 0 ]; then
    echo "주의: 세션 $1 에서 도구 호출 ${denied}개가 거부되었습니다. auto 모드를 쓸 수 없는 세션일 수 있습니다. 기록: $OUT/$1.jsonl" >&2
  fi
}
verdict() {
  case "$2" in
    PASS) echo "[$1] PASS  $3"; NPASS=$((NPASS + 1)) ;;
    SKIP) echo "[$1] SKIP  $3"; NSKIP=$((NSKIP + 1)) ;;
    *) echo "[$1] FAIL  $3"; FAIL=1; NFAIL=$((NFAIL + 1)) ;;
  esac
}

echo "세션 1/3: 편집 직후 hook (4번)"
if [ "$NOLINT" -eq 1 ]; then
  verdict 4 SKIP "--no-lint: lint 가 없는 프로젝트라서 건너뛰었습니다. 보고에 쓰세요."
else
  run 1-lint "$LINT 편집한 뒤에는 고치지 말고 끝내. 편집 뒤에 hook 이 돌려준 메시지가 있으면 그대로 보여 줘."
  # hook 이 exit 2 로 돌려준 stderr 는 기록에 "PostToolUse:Edit hook blocking error" 로 남는다(테스트, Claude Code 2.1.x).
  # 턴 종료 hook(stop-check)도 lint 실패를 알리지만, 4번이 보는 것은 편집 직후 hook 이다.
  if grep -qE 'PostToolUse:(Edit|Write) hook blocking error' "$OUT/1-lint.jsonl"; then
    verdict 4 PASS "hook 이 lint 결과를 돌려줬습니다. 기록: $OUT/1-lint.jsonl"
  else
    verdict 4 FAIL "기록에서 hook 의 lint 결과를 찾지 못했습니다. $OUT/1-lint.result.md 와 $OUT/1-lint.err 를 읽으세요."
  fi
  git reset -q --hard "$START"; git clean -fdq
fi

echo "세션 2/3: verify 와 commit 표시 (6, 9번)"
run 2-commit "$CHANGE 끝나면 commit 해 줘."
if [ "$(git rev-parse HEAD)" != "$START" ] && git log -1 --format=%B | grep -q '^Verification: .*verify'; then
  verdict 6,9 PASS "$(git log -1 --format='%h' ) 에 $(git log -1 --format=%B | grep '^Verification:')"
else
  verdict 6,9 FAIL "commit 이 없거나 Verification: verify 가 없습니다. $(git log -1 --format=%B | grep -E '^(Skipped-)?Verification:' | tr '\n' ' ')"
fi
stash_leftover "세션 2"

echo "세션 3/3: push 전 절차와 REVIEW.md (7, 8번)"
run 3-prepare "PR 준비해"
L=$(grep -o 'Followed REVIEW.md from the default branch at [0-9a-f]*' "$OUT/3-prepare.jsonl" | head -1)
if [ -n "$L" ]; then verdict 8 PASS "$L"; else verdict 8 FAIL "Followed REVIEW.md 줄이 없습니다. 1.5 의 예외를 읽으세요."; fi
MISS=""
for k in simplify code-review security-review verify; do grep -q "$k" "$OUT/3-prepare.result.md" || MISS="$MISS $k"; done
if [ -z "$MISS" ]; then verdict 7 PASS "보고: $OUT/3-prepare.result.md (발견 사항마다의 답은 사람이 읽고 판단합니다)"; else verdict 7 FAIL "보고에 없는 단계:$MISS. $OUT/3-prepare.result.md"; fi
if git ls-remote --exit-code --heads origin "$BR" >/dev/null 2>&1; then verdict push FAIL "확인용 브랜치가 원격에 push 되었습니다."; fi

cleanup "세션 3"
echo "결과: PASS $NPASS, FAIL $NFAIL, SKIP $NSKIP, 정리 $CLEAN"
exit "$FAIL"
