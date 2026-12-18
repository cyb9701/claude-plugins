#!/bin/bash
# push-guard-test.sh: .githooks/pre-push 가 default branch 로 가는 push 만 막는지 확인한다.
#   RELEASE_BRANCHES 를 정했을 때 출시 브랜치에 커밋을 더하는 push 를 막는지도 확인한다.
#
# 사용법:
#   scripts/push-guard-test.sh
#
# 이 스크립트가 있는 이유:
#   이 hook 은 비공개 저장소 + GitHub Free 에서 default branch 를 지키는 유일한 장치다(플레이북 D5-13).
#   hook 이 조용히 깨지면 아무것도 막지 않는다. hook 을 고쳤을 때와 새 컴퓨터에 설치했을 때 이 스크립트로 확인한다.
#   deny 규칙이 놓치는 명령 형식(D5-12)을 모두 넣었다.
#
# 임시 저장소와 임시 원격(bare)에서 실행한다. 이 저장소와 원격은 바꾸지 않는다.
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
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
mkdir -p "$T/repo/.githooks"
cp "$ROOT/.githooks/pre-push" "$T/repo/.githooks/" || exit 1
# 프로젝트는 RELEASE_BRANCHES 에 값을 넣는다(trunk-based-rules.md 13절 1번). 이 테스트는 빈 값에서 시작해서 뒤에서 값을 넣는다.
# 복사한 hook 만 바꾼다. 맞추지 않으면 값을 넣은 프로젝트에서 테스트가 실패한다(2026-12-18, 실제 프로젝트).
sed -i.orig "s#^RELEASE_BRANCHES=.*#RELEASE_BRANCHES=''#" "$T/repo/.githooks/pre-push" && rm -f "$T/repo/.githooks/pre-push.orig"
chmod +x "$T/repo/.githooks/pre-push"
cd "$T/repo" || exit 1
git config user.email "test@example.invalid"
git config user.name "push guard test"
git config core.hooksPath .githooks
git remote add origin "$T/remote.git"
echo 0 >f.txt && git add f.txt && git commit -q -m init
# 원격의 main 을 hook 없이 만든다. 그다음 origin/HEAD 를 정한다(6.4 의 1번).
git push -q --no-verify -u origin main
git remote set-head origin main >/dev/null

# try 가 보는 원격 브랜치. 출시 브랜치를 확인할 때만 바꾼다.
REF=main
remote_main() { git --git-dir="$T/remote.git" rev-parse -q --verify "refs/heads/$REF" || echo 없음; }
change() { echo "$RANDOM$RANDOM" >>f.txt && git commit -q -am "change"; }
# try <설명> <기대: 막음|통과> <명령...>: 종료 코드와 원격 main 의 변화로 판정한다.
# 보낼 commit 이 없으면 git 은 hook 을 부르지 않는다. 그래서 막음을 기대하는 경우 앞에는 change 로 새 commit 을 만든다.
try() {
  local desc=$1 want=$2; shift 2
  local before after code
  before=$(remote_main)
  "$@" >/dev/null 2>&1; code=$?
  after=$(remote_main)
  if [ "$code" -ne 0 ] && [ "$before" = "$after" ]; then got=막음; elif [ "$code" -eq 0 ]; then got=통과; else got="실패(code $code, main 바뀜)"; fi
  ok "$desc" "$got" "$want"
}

change
try "git push origin main" 막음 git push origin main
try "대상 없는 git push (main 의 upstream 이 origin/main)" 막음 git push
try "main 에서 git push -u origin HEAD" 막음 git push -u origin HEAD
try "git -C <경로> push origin main" 막음 git -C "$T/repo" push origin main
try "git push origin +main (force)" 막음 git push origin +main
try "git push origin HEAD:refs/heads/main" 막음 git push origin HEAD:refs/heads/main
git switch -q -c feat
change
try "작업 브랜치 git push -u origin feat" 통과 git push -u origin feat
try "작업 브랜치를 main 으로: git push origin feat:main" 막음 git push origin feat:main
try "main 지우기: git push origin :main" 막음 git push origin :main
feat_before=$(git --git-dir="$T/remote.git" rev-parse refs/heads/feat)
change
try "작업 브랜치와 main 을 한 번에 push 하면 막는다" 막음 git push origin feat main
ok "위 push 에서 feat 도 원격에 가지 않았다 (git 은 hook 이 실패하면 아무 ref 도 보내지 않는다)" "$(git --git-dir="$T/remote.git" rev-parse refs/heads/feat)" "$feat_before"

try "원격 이름 대신 URL 로 main 에 push" 막음 git push "$T/remote.git" HEAD:main
try "로컬 ref 에 공백이 있는 형식" 막음 git push origin 'HEAD@{0 seconds ago}:refs/heads/main'
git tag origin/main
try "origin/main 이라는 태그가 있어도 막는다" 막음 git push origin HEAD:main
git tag -d origin/main >/dev/null
try "로컬 main 을 다른 이름으로 push 하는 것은 막지 않는다" 통과 git push origin main:refs/heads/from-main

# default branch 가 main 이 아닌 저장소: 이름을 origin/HEAD 에서 읽는다.
git push -q --no-verify origin feat:develop
git remote set-head origin develop >/dev/null
try "default branch 가 develop 이면 main 으로의 push 는 막지 않는다" 통과 git push origin feat:main
change
try "default branch 가 develop 이면 develop 으로의 push 를 막는다" 막음 git push origin feat:develop
git remote set-head origin main >/dev/null

# origin/HEAD 가 없으면 막지 않고 알린다. 모든 push 를 막으면 작업 브랜치도 push 할 수 없기 때문이다.
git remote set-head origin -d
msg=$(git push origin HEAD:refs/heads/feat2 2>&1); code=$?
ok "origin/HEAD 가 없으면 알리고 통과시킨다" "$code/$(printf '%s' "$msg" | grep -c 'set-head')" "0/1"
# 그때도 hook 의 맨 끝에 더한 줄(Git LFS)은 실행된다.
cp .githooks/pre-push "$T/pre-push.orig"
echo 'printf "%s\n" "$INPUT" >"'"$T"'/tail.out"' >>.githooks/pre-push
change
git push origin HEAD:refs/heads/feat2 >/dev/null 2>&1
ok "origin/HEAD 가 없어도 맨 끝에 더한 줄이 표준 입력을 받는다" "$(grep -c refs/heads/feat2 "$T/tail.out" 2>/dev/null)" "1"
cp "$T/pre-push.orig" .githooks/pre-push
git remote set-head origin main >/dev/null

# 막지 못하는 것을 기록한다. 이 줄이 FAIL 이면 hook 이 --no-verify 에도 실행된다는 뜻이다(git 이 바뀜).
# 지금 원격 main 은 feat 의 앞선 commit 이다(develop 경우). 그래서 feat 에서 fast-forward 로 보낸다.
change
try "git push --no-verify origin HEAD:main 은 막지 못한다 (deny 규칙이 Claude 를 막는다)" 통과 git push --no-verify origin HEAD:main

# 출시 브랜치 (RELEASE_BRANCHES). 템플릿의 기본값은 빈 값이다.
git switch -q -c release/1.5
git push -q --no-verify origin release/1.5
REF=release/1.5
change
try "RELEASE_BRANCHES 가 비어 있으면 출시 브랜치로의 push 를 막지 않는다" 통과 git push origin release/1.5
sed -i.bak "s#^RELEASE_BRANCHES=''#RELEASE_BRANCHES='release/* hotfix/*'#" .githooks/pre-push
ok "테스트용 hook 에 RELEASE_BRANCHES 를 넣었다" "$(grep -c "^RELEASE_BRANCHES='release/\* hotfix/\*'" .githooks/pre-push)" "1"
change
try "출시 브랜치에 커밋을 더하는 push 를 막는다" 막음 git push origin release/1.5
git branch -q -u origin/release/1.5
msg=$(git push 2>&1); code=$?
ok "대상 없는 git push 도 hook 이 막는다 (upstream 이 origin/release/1.5)" "$code/$(printf '%s' "$msg" | grep -c '출시 브랜치')" "1/1"
try "force push 도 막는다" 막음 git push origin +release/1.5
try "다른 브랜치에서 HEAD:refs/heads/release/1.5 로 보내도 막는다" 막음 git push origin HEAD:refs/heads/release/1.5
REF=release/1.6
try "출시 브랜치를 새로 자르는 push 는 막지 않는다" 통과 git push origin HEAD:refs/heads/release/1.6
git --git-dir="$T/remote.git" update-ref refs/heads/release/1.5.1 "$(git rev-parse HEAD~1)"
REF=release/1.5.1
try "release/x.y.z 형식에도 맞는다" 막음 git push origin HEAD:release/1.5.1
REF=hotfix/2
git --git-dir="$T/remote.git" update-ref refs/heads/hotfix/2 "$(git rev-parse HEAD~1)"
try "공백으로 나눈 두 번째 패턴에도 맞는다" 막음 git push origin HEAD:hotfix/2
mkdir -p release && echo x >release/note.txt
REF=release/1.5
try "패턴과 이름이 맞는 폴더가 있어도 패턴으로 비교한다" 막음 git push origin HEAD:release/1.5
rm -rf release
git switch -q -c fix/1.5-crash
change
REF=fix/1.5-crash
try "cherry-pick 브랜치(fix/1.5-...)를 새로 만드는 push 는 막지 않는다" 통과 git push -u origin fix/1.5-crash
# 위의 push 는 새 브랜치라서 패턴을 보지 않고 통과한다. 이미 원격에 있는 브랜치에 더하는 push 로 패턴이 맞지 않는 것을 확인한다.
change
try "패턴에 맞지 않는 브랜치(fix/1.5-...)에 커밋을 더하는 push 는 막지 않는다" 통과 git push origin fix/1.5-crash
REF=release/1.6
git push -q --no-verify origin HEAD:release/1.6
try "출시 브랜치를 지우는 push 는 막지 않는다 (4절의 삭제)" 통과 git push origin :release/1.6
cp .githooks/pre-push.bak .githooks/pre-push && rm -f .githooks/pre-push.bak

echo "결과: PASS $PASS, FAIL $FAIL"
[ "$FAIL" -eq 0 ]
