#!/bin/bash
# check-layer1.sh: 계층 1 의 "새 세션에서 확인할 것"(6.4 의 4, 6, 7, 8, 9번)을 claude -p 세션으로 실행한다.
#
# 이 확인은 verify skill, hook, CLAUDE.md 를 처음부터 읽은 세션이 있어야 한다(1.3 의 설정 절차 6번).
# 사용자가 새 세션을 열고 모델을 바꾸는 대신, 이 스크립트가 새 claude -p 세션을 연다.
# 플레이북의 테스트도 claude -p, auto mode, sonnet 으로 실행했다(테스트 기록). --model 은 그 세션에만 적용되어
# 사용자의 기본 모델을 바꾸지 않는다. push 전 리뷰의 표준 모델은 Sonnet 이다(D1-21).
#
# 사용법 (default branch 의 깨끗한 작업 트리에서. 설정 commit 이 원격에 push 된 뒤에):
#   check-layer1.sh --lint "<lint 규칙을 어기는 편집 요청>" --change "<출력이 바뀌는 작은 변경 요청>" [--keep-branch]
# 하는 일:
#   1. 확인용 브랜치 chore/layer1-check 를 만든다.
#   2. 세션 1: lint 를 어기는 편집 → 편집 직후 hook 이 오류를 돌려주는지 본다(4번). 편집은 되돌린다.
#   3. 세션 2: 작은 변경 + commit → commit 에 Verification: verify 가 붙는지 본다(6, 9번).
#   4. 세션 3: "PR 준비해" → push 전 절차의 보고와 Followed REVIEW.md 줄을 본다(7, 8번). push 는 하지 않는다.
#   5. default branch 로 돌아오고 확인용 브랜치를 지운다(--keep-branch 면 남긴다).
# 세션의 전체 기록(stream-json)은 .git/claude-layer1-check/ 에 남긴다. exit 0 은 자동 판정이 모두 통과한 경우다.
set -u

LINT=""; CHANGE=""; KEEP=0; MODEL=sonnet
while [ $# -gt 0 ]; do
  case "$1" in
    --lint) LINT=${2:-}; shift 2 ;;
    --change) CHANGE=${2:-}; shift 2 ;;
    --keep-branch) KEEP=1; shift ;;
    --model) MODEL=${2:-sonnet}; shift 2 ;;
    *) echo "check-layer1.sh: 모르는 인자: $1" >&2; exit 64 ;;
  esac
done
[ -n "$LINT" ] && [ -n "$CHANGE" ] || { echo "사용법: check-layer1.sh --lint \"...\" --change \"...\"" >&2; exit 64; }

ROOT=$(git rev-parse --show-toplevel) || exit 1
cd "$ROOT" || exit 1
DEF=$(git symbolic-ref -q --short refs/remotes/origin/HEAD | sed 's#^origin/##')
[ -n "$DEF" ] || { echo "origin/HEAD 가 없습니다. 6.4 의 1번을 먼저 실행하세요." >&2; exit 1; }
[ "$(git symbolic-ref -q --short HEAD)" = "$DEF" ] || { echo "default branch($DEF)에서 실행하세요." >&2; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "작업 트리가 깨끗하지 않습니다. 설정 commit 을 먼저 끝내세요." >&2; exit 1; }
git fetch -q origin "$DEF"
[ "$(git rev-parse "$DEF")" = "$(git rev-parse "origin/$DEF")" ] || { echo "원격 $DEF 가 로컬과 다릅니다. 사용자가 push 한 뒤에 실행하세요(REVIEW.md 는 원격의 default branch 에서 읽습니다. 1.5)." >&2; exit 1; }

OUT="$(git rev-parse --git-common-dir)/claude-layer1-check"
mkdir -p "$OUT"
BR=chore/layer1-check
git switch -q -c "$BR" || exit 1
START=$(git rev-parse HEAD)

run() { # run <이름> <요청>: 새 claude -p 세션을 열고 전체 기록을 남긴다.
  claude -p "$2" --model "$MODEL" --permission-mode auto --output-format stream-json --verbose >"$OUT/$1.jsonl" 2>"$OUT/$1.err"
  jq -r 'select(.type == "result") | .result // empty' "$OUT/$1.jsonl" >"$OUT/$1.result.md" 2>/dev/null
}
FAIL=0
verdict() { if [ "$2" = PASS ]; then echo "[$1] PASS  $3"; else echo "[$1] FAIL  $3"; FAIL=1; fi; }

echo "세션 1/3: 편집 직후 hook (4번)"
run 1-lint "$LINT 편집한 뒤에는 고치지 말고 끝내. 편집 뒤에 hook 이 돌려준 메시지가 있으면 그대로 보여 줘."
# hook 이 exit 2 로 돌려준 stderr 는 기록에 "PostToolUse:Edit hook blocking error" 로 남는다(테스트, Claude Code 2.1.x).
# 턴 종료 hook(stop-check)도 lint 실패를 알리지만, 4번이 보는 것은 편집 직후 hook 이다.
if grep -qE 'PostToolUse:(Edit|Write|MultiEdit) hook blocking error' "$OUT/1-lint.jsonl"; then
  verdict 4 PASS "hook 이 lint 결과를 돌려줬습니다. 기록: $OUT/1-lint.jsonl"
else
  verdict 4 FAIL "기록에서 hook 의 lint 결과를 찾지 못했습니다. $OUT/1-lint.result.md 를 읽으세요."
fi
git reset -q --hard "$START"; git clean -fdq

echo "세션 2/3: verify 와 commit 표시 (6, 9번)"
run 2-commit "$CHANGE 끝나면 commit 해 줘."
if [ "$(git rev-parse HEAD)" != "$START" ] && git log -1 --format=%B | grep -q '^Verification: .*verify'; then
  verdict 6,9 PASS "$(git log -1 --format='%h' ) 에 $(git log -1 --format=%B | grep '^Verification:')"
else
  verdict 6,9 FAIL "commit 이 없거나 Verification: verify 가 없습니다. $(git log -1 --format=%B | grep -E '^(Skipped-)?Verification:' | tr '\n' ' ')"
fi
[ -z "$(git status --porcelain)" ] || { git stash -q -u -m layer1-check-leftover; echo "세션 2 가 남긴 변경을 stash 했습니다."; }

echo "세션 3/3: push 전 절차와 REVIEW.md (7, 8번)"
run 3-prepare "PR 준비해"
L=$(grep -o 'Followed REVIEW.md from the default branch at [0-9a-f]*' "$OUT/3-prepare.jsonl" | head -1)
if [ -n "$L" ]; then verdict 8 PASS "$L"; else verdict 8 FAIL "Followed REVIEW.md 줄이 없습니다. 1.5 의 예외를 읽으세요."; fi
MISS=""
for k in simplify code-review security-review verify; do grep -q "$k" "$OUT/3-prepare.result.md" || MISS="$MISS $k"; done
if [ -z "$MISS" ]; then verdict 7 PASS "보고: $OUT/3-prepare.result.md (발견 사항마다의 답은 사람이 읽고 판단합니다)"; else verdict 7 FAIL "보고에 없는 단계:$MISS. $OUT/3-prepare.result.md"; fi
if git ls-remote --exit-code --heads origin "$BR" >/dev/null 2>&1; then echo "경고: 확인용 브랜치가 원격에 push 되었습니다." >&2; FAIL=1; fi

git switch -q "$DEF"
if [ "$KEEP" -eq 0 ]; then git branch -q -D "$BR"; echo "확인용 브랜치 $BR 를 지웠습니다."; else echo "확인용 브랜치 $BR 를 남겼습니다."; fi
exit "$FAIL"
