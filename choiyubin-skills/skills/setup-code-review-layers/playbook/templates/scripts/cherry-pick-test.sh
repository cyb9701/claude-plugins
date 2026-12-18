#!/bin/bash
# cherry-pick-test.sh: scripts/cherry-pick.sh 의 filter 와 verify 가 맞게 판정하는지 확인한다.
#
# 사용법:
#   scripts/cherry-pick-test.sh
#
# 이 스크립트가 있는 이유:
#   라벨을 지우지 않으므로 "아직 넣지 않은 PR" 은 이 스크립트의 판정이 전부다(trunk-based-rules.md 6절).
#   판정이 틀리면 수정이 출시에서 빠지거나 같은 수정을 두 번 넣는다. merge-pr.sh 는 verify 가 통과한 PR 의 AI 리뷰를 보지 않는다.
#   verify 가 너무 넓으면 리뷰를 받지 않은 코드가 출시 브랜치에 들어간다.
#   GitHub 의 squash merge 는 git merge --squash 와 commit 으로 흉내 낸다. pending 은 gh 를 써서 여기서 실행하지 않는다.
#
# 임시 저장소와 임시 원격(bare)에서 실행한다. 이 저장소와 원격은 바꾸지 않는다.
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
CP="$ROOT/scripts/cherry-pick.sh"
T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

PASS=0; FAIL=0
ok() { # ok <설명> <실제> <기대>
  if [ "$2" = "$3" ]; then PASS=$((PASS + 1)); echo "PASS  $1"
  else FAIL=$((FAIL + 1)); echo "FAIL  $1 (실제: $2, 기대: $3)"; fi
}

git init -q --bare "$T/remote.git"
git init -q -b main "$T/repo"
cd "$T/repo" || exit 1
git config user.email "test@example.invalid"
git config user.name "cherry-pick test"
git remote add origin "$T/remote.git"

# commit_file <파일> <내용> <메시지>
commit_file() { printf '%s\n' "$2" >"$1" && git add "$1" && git commit -q -m "$3"; }
# squash_into <브랜치> <제목> <설명 브랜치>: GitHub 의 squash merge 를 흉내 낸다.
# 기본 메시지가 "Pull request title and commit details" 이면 제목은 PR 제목, 본문은 커밋의 메시지다.
squash_into() {
  local target=$1 title=$2 from=$3 body
  body=$(git log --reverse --format=%B "$target..$from")
  git switch -q "$target"
  git merge -q --squash "$from" >/dev/null
  git commit -q -m "$title" -m "$body"
}

commit_file a.txt a "feat: A (#1)"
A=$(git rev-parse HEAD)
git push -q origin main
git remote set-head origin main >/dev/null
git branch release/1.5
git push -q origin release/1.5
git tag v1.5.0-rc.1 release/1.5

commit_file f.txt f "fix: F (#11)"; F=$(git rev-parse HEAD)
commit_file x.txt x "feat: X (#12)"; X=$(git rev-parse HEAD)
commit_file g.txt g "fix: G (#13)"; G=$(git rev-parse HEAD)
commit_file a.txt a2 "fix: H changes A (#14)"; H=$(git rev-parse HEAD)
git push -q origin main

# F 를 cherry-pick PR 로 넣는다.
git switch -q --no-track -c fix/1.5-f origin/release/1.5
git cherry-pick -x "$F" >/dev/null
ok "cherry-pick -x 가 줄을 붙였다" "$(git log -1 --format=%B | grep -c "^(cherry picked from commit $F)$")" "1"
ok "verify: 변경 그대로 옮긴 커밋은 통과한다" "$(sh "$CP" verify origin/release/1.5 HEAD origin/main >/dev/null; echo $?)" "0"
squash_into release/1.5 "fix: F (#11) (#21)" fix/1.5-f
git push -q origin release/1.5
git tag v1.5.0-rc.2 release/1.5
git tag v1.5.0 v1.5.0-rc.2

# 심사 중(rc.2 를 제출한 뒤)에 G 를 넣는다. 승인된 v1.5.0 에는 G 가 없다.
git switch -q --no-track -c fix/1.5-g origin/release/1.5
git cherry-pick -x "$G" >/dev/null
squash_into release/1.5 "fix: G (#13) (#22)" fix/1.5-g
git push -q origin release/1.5
git fetch -q origin

list() { printf '%s #11 F\n%s #12 X\n%s #13 G\n%s #1 A\n' "$F" "$X" "$G" "$A"; }
out=$(list | sh "$CP" filter origin/release/1.5 | cut -d' ' -f2 | tr '\n' ' ')
ok "filter 브랜치: 자르기 전(A)과 cherry-pick 한 것(F, G)은 거르고 X 만 남는다" "$out" "#12 "
out=$(list | sh "$CP" filter v1.5.0 | cut -d' ' -f2 | tr '\n' ' ')
ok "filter 태그: 승인 뒤에 브랜치에 넣은 G 는 v1.5.0 에 없다고 나온다" "$out" "#12 #13 "
out=$(list | sh "$CP" filter origin/main | wc -l | tr -d ' ')
ok "filter: default branch 에는 모두 들어 있다" "$out" "0"

msg=$(printf '%s #99 없음\n' "0123456789012345678901234567890123456789" | sh "$CP" filter origin/release/1.5 2>&1); code=$?
ok "filter: 저장소에 없는 커밋은 '들어 있지 않음'이 아니라 판정하지 못함(exit 2)" "$code/$(printf '%s' "$msg" | grep -c '판정하지 못함')" "2/1"
code=$(list | sh "$CP" filter origin/release/9.9 >/dev/null 2>&1; echo $?)
ok "filter: 없는 대상은 exit 2" "$code" "2"

# squash 기본 메시지가 PR 제목만이면 -x 줄이 사라진다. 그러면 넣은 수정을 넣지 않았다고 판정한다(5절의 전제).
git switch -q --no-track -c fix/1.5-h origin/release/1.5
git cherry-pick -x "$H" >/dev/null
git switch -q release/1.5
git merge -q --squash fix/1.5-h >/dev/null
git commit -q -m "fix: H changes A (#14) (#23)"
out=$(printf '%s #14 H\n' "$H" | sh "$CP" filter release/1.5 | wc -l | tr -d ' ')
ok "filter: -x 줄이 없는 squash 는 찾지 못한다 (기본 메시지 설정이 전제인 이유)" "$out" "1"
git reset -q --hard origin/release/1.5

# verify 가 막는 경우
git switch -q --no-track -c fix/1.5-conflict origin/release/1.5
git cherry-pick -x "$H" >/dev/null
printf 'a2 고침\n' >a.txt && git commit -q -a --amend --no-edit
msg=$(sh "$CP" verify origin/release/1.5 HEAD origin/main); code=$?
ok "verify: 옮기면서 고친 커밋은 막는다" "$code/$(printf '%s' "$msg" | grep -c '변경이 다름')" "1/1"

# 공백만 바꾼 커밋. 전의 patch-id 비교는 이 세 경우를 같다고 봤다(2026-12-18, 보안 리뷰).
# whitespace_case <브랜치> <원본의 줄> <고친 줄>: 원본을 cherry-pick 한 뒤 내용을 고쳐 amend 한다.
git switch -q main
commit_file url.txt 'url = "a b"' "fix: URL (#15)"; U=$(git rev-parse HEAD)
git push -q origin main
git switch -q --no-track -c fix/1.5-ws origin/release/1.5
git cherry-pick -x "$U" >/dev/null
printf 'url = "ab"\n' >url.txt && git commit -q -a --amend --no-edit
msg=$(sh "$CP" verify origin/release/1.5 HEAD origin/main); code=$?
ok "verify: 문자열 안의 공백만 바꾼 커밋은 막는다" "$code/$(printf '%s' "$msg" | grep -c '변경이 다름')" "1/1"

git switch -q --no-track -c fix/1.5-indent origin/release/1.5
git cherry-pick -x "$U" >/dev/null
printf '  url = "a b"\n' >url.txt && git commit -q -a --amend --no-edit
code=$(sh "$CP" verify origin/release/1.5 HEAD origin/main >/dev/null; echo $?)
ok "verify: 들여쓰기만 바꾼 커밋은 막는다 (YAML 의 키를 옮기는 경우)" "$code" "1"

git switch -q --no-track -c fix/1.5-mode origin/release/1.5
git cherry-pick -x "$U" >/dev/null
chmod +x url.txt && git add url.txt && git commit -q --amend --no-edit
code=$(sh "$CP" verify origin/release/1.5 HEAD origin/main >/dev/null; echo $?)
ok "verify: 파일 mode 만 바꾼 커밋은 막는다" "$code" "1"

git switch -q --no-track -c fix/1.5-nox origin/release/1.5
git cherry-pick "$H" >/dev/null
msg=$(sh "$CP" verify origin/release/1.5 HEAD origin/main); code=$?
ok "verify: -x 줄이 없는 커밋은 막는다" "$code/$(printf '%s' "$msg" | grep -c "줄이 없습니다")" "1/1"

git switch -q --no-track -c side "$A"
commit_file s.txt s "side"
S=$(git rev-parse HEAD)
git switch -q --no-track -c fix/1.5-side origin/release/1.5
git cherry-pick -x "$S" >/dev/null
msg=$(sh "$CP" verify origin/release/1.5 HEAD origin/main); code=$?
ok "verify: 원본이 default branch 에 없는 커밋은 막는다" "$code/$(printf '%s' "$msg" | grep -c 'default branch 에 없습니다')" "1/1"

git switch -q --no-track -c fix/1.5-two origin/release/1.5
git cherry-pick -x "$H" >/dev/null
commit_file extra.txt extra "손으로 더한 커밋"
msg=$(sh "$CP" verify origin/release/1.5 HEAD origin/main); code=$?
ok "verify: cherry-pick 뒤에 더한 커밋이 하나라도 있으면 막는다" "$code/$(printf '%s' "$msg" | grep -c '^같음:')" "1/1"

# merge 커밋 앞의 커밋은 올바른 cherry-pick 이다. 그래야 merge 커밋의 판정까지 간다.
git switch -q --no-track -c cp-h origin/release/1.5
git cherry-pick -x "$H" >/dev/null
git switch -q --no-track -c fix/1.5-merge origin/release/1.5
git merge -q --no-ff -m "merge cp-h" cp-h
msg=$(sh "$CP" verify origin/release/1.5 HEAD origin/main); code=$?
ok "verify: merge 커밋은 막는다" "$code/$(printf '%s' "$msg" | grep -c 'merge 커밋입니다')" "1/1"

# 출시 브랜치의 커밋을 다른 출시 브랜치로 다시 cherry-pick 하면 줄이 두 개다. 마지막 줄(출시 브랜치의 커밋)이 원본이다.
git switch -q --no-track -c fix/1.5-twice origin/release/1.5
git cherry-pick -x "$(git rev-parse cp-h)" >/dev/null
ok "줄이 두 개인 커밋을 만들었다" "$(git log -1 --format=%B | grep -c '^(cherry picked from commit ')" "2"
msg=$(sh "$CP" verify origin/release/1.5 HEAD origin/main); code=$?
ok "verify: 줄이 두 개면 마지막 줄을 원본으로 보고, 그 커밋이 default branch 에 없어서 막는다" "$code/$(printf '%s' "$msg" | grep -c 'default branch 에 없습니다')" "1/1"

# 이미 출시 브랜치에 넣은 원본을 다시 넣는 PR (보통 넣은 뒤 되돌린 변경). F 는 #21 로 release/1.5 에 들어 있다.
git switch -q --no-track -c fix/1.5-again origin/release/1.5
git revert --no-edit HEAD~1 >/dev/null
git push -q origin HEAD:refs/heads/tmp-reverted
git cherry-pick -x "$F" >/dev/null
msg=$(sh "$CP" verify origin/tmp-reverted HEAD origin/main); code=$?
ok "verify: 원본이 이미 출시 브랜치에 들어 있으면 막는다" "$code/$(printf '%s' "$msg" | grep -c '이미')" "1/1"


code=$(sh "$CP" verify origin/release/1.5 origin/release/1.5 origin/main >/dev/null; echo $?)
ok "verify: 커밋이 없는 범위는 막는다" "$code" "1"

# 두 커밋을 한 PR 로 옮기는 경우와, 이미 cherry-pick 한 커밋을 다시 cherry-pick 한 경우(줄이 두 개)
git switch -q --no-track -c fix/1.5-pair origin/release/1.5
git cherry-pick -x "$X" "$H" >/dev/null
ok "verify: 여러 커밋을 모두 그대로 옮겼으면 통과한다" "$(sh "$CP" verify origin/release/1.5 HEAD origin/main >/dev/null; echo $?)" "0"

# 이 경우는 main 을 바꾸므로 맨 뒤에 둔다.
# default branch 에서 원본을 되돌린 경우
git switch -q main
git revert --no-edit "$X" >/dev/null
git push -q origin main
git switch -q --no-track -c fix/1.5-reverted origin/release/1.5
git cherry-pick -x "$X" >/dev/null
msg=$(sh "$CP" verify origin/release/1.5 HEAD origin/main); code=$?
ok "verify: default branch 에서 되돌린 원본이면 막는다" "$code/$(printf '%s' "$msg" | grep -c '되돌렸습니다')" "1/1"

code=$(sh "$CP" nope >/dev/null 2>&1; echo $?)
ok "모르는 하위 명령은 exit 64" "$code" "64"

echo "결과: PASS $PASS, FAIL $FAIL"
[ "$FAIL" -eq 0 ]
