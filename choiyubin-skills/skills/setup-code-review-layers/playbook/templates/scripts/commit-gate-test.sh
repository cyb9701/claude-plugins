#!/bin/bash
# commit-gate-test.sh: .claude/hooks/record-check.sh 와 .githooks/commit-msg 가 규칙대로 동작하는지 확인한다.
#
# 사용법:
#   scripts/commit-gate-test.sh
#
# 이 스크립트가 있는 이유:
#   commit gate 는 git 의 trailer 처리, Claude Code 의 hook 입력 형식, 환경 변수에 기댄다.
#   git 이나 Claude Code 의 버전이 바뀌면 조용히 깨질 수 있다. gate 가 깨지면 모든 commit 이 none 으로 표시된다.
#   hook 을 고쳤을 때와 새 컴퓨터에 설치했을 때 이 스크립트로 확인한다.
#
# 임시 저장소에서 실행한다. 이 저장소의 commit, 설정, gate.log 는 바꾸지 않는다.
# 내 전역 git 설정(commit.template 등)이 결과를 바꾸지 않게 전역 설정을 끄고 실행한다.
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset CLAUDE_CODE_SESSION_ID COMMIT_GATE

mkdir -p "$T/repo/.claude/hooks" "$T/repo/.githooks"
cp "$ROOT/.claude/hooks/record-check.sh" "$T/repo/.claude/hooks/" || exit 1
cp "$ROOT/.githooks/commit-msg" "$T/repo/.githooks/" || exit 1
# 저장소의 기본 모드가 enforce 여도 테스트는 같은 조건에서 실행한다.
sed -i.bak 's/^DEFAULT_MODE=.*/DEFAULT_MODE=observe/' "$T/repo/.githooks/commit-msg" && rm -f "$T/repo/.githooks/commit-msg.bak"
cd "$T/repo" || exit 1
git init -q -b main
git config user.email "test@example.invalid"
git config user.name "commit gate test"
git config core.hooksPath .githooks

PASS=0
FAIL=0
LOG=.git/claude-verification/gate.log
ok() {
  if [ "$2" = "$3" ]; then
    PASS=$((PASS + 1))
    echo "PASS $1"
  else
    FAIL=$((FAIL + 1))
    echo "FAIL $1: 기대 [$3] 실제 [$2]"
  fi
}
stamp() { git log -1 --format='%(trailers:key=Verification,valueonly,separator=%x2C)' | tr -d '\n'; }
change() {
  echo "$RANDOM$RANDOM" >>f.txt
  git add -A
}
record() { printf '%s' "$1" | CLAUDE_PROJECT_DIR="$T/repo" .claude/hooks/record-check.sh; }
lines() { [ -f "$LOG" ] && wc -l <"$LOG" | tr -d ' ' || echo 0; }

# 세션 밖의 commit
change
git commit -q -m "init"
ok "세션 밖의 commit 은 none" "$(stamp)" "none"
change
git commit -q -m "human" -m "Verification: manual"
ok "세션 밖의 commit 은 이미 있는 표시를 둔다" "$(stamp)" "manual"
ok "세션 밖의 commit 은 기록하지 않는다" "$(lines)" "0"

# 기록 hook
record '{"session_id":"s1","hook_event_name":"PostToolUse","tool_name":"Skill","tool_input":{"skill":"verify"}}'
change
CLAUDE_CODE_SESSION_ID=s1 git commit -q -m "verified"
ok "Claude 가 호출한 verify 를 표시한다" "$(stamp)" "verify"
record '{"session_id":"s1","hook_event_name":"UserPromptExpansion","command_name":"code-review","command_args":"medium"}'
change
CLAUDE_CODE_SESSION_ID=s1 git commit -q -m "both" -m "Verification: fake"
ok "내가 입력한 /code-review 를 표시하고, 메시지의 표시는 바꾼다" "$(stamp)" "code-review, verify"
record '{"session_id":"s2","hook_event_name":"PostToolUse","tool_name":"Skill","tool_input":{"skill":"some-plugin:code-review"}}'
record '{"session_id":"s2","hook_event_name":"PostToolUse","tool_name":"Skill","tool_input":{"skill":"simplify"}}'
ok "다른 skill 은 기록하지 않는다" "$([ -f .git/claude-verification/session-s2 ] && echo 있음 || echo 없음)" "없음"
record '{"session_id":"s3","hook_event_name":"PostToolUse","tool_name":"Skill","tool_input":{"skill":"apps/web:verify"}}'
ok "패키지 폴더의 verify 를 기록한다" "$(cat .git/claude-verification/session-s3 2>/dev/null)" "verify"

# observe
change
CLAUDE_CODE_SESSION_ID=s2 git commit -q -m "unverified"
ok "observe 는 막지 않고 none 으로 표시한다" "$(stamp)" "none"
ok "observe 는 would-block 을 기록한다" "$(tail -n 1 "$LOG" | cut -f2,3)" "$(printf 'observe\twould-block')"
change
CLAUDE_CODE_SESSION_ID=s2 git commit -q -m "docs" -m "Skipped-Verification: 문서만 바꿈"
ok "이유가 있으면 skipped-with-reason 을 기록한다" "$(tail -n 1 "$LOG" | cut -f3)" "skipped-with-reason"
ok "이유와 표시가 둘 다 남는다" "$(git log -1 --format='%(trailers:key=Skipped-Verification,valueonly)' | tr -d '\n')/$(stamp)" "문서만 바꿈/none"
# Claude Code 는 Co-Authored-By 를 별도 문단으로 맨 끝에 붙인다. 이유가 마지막 문단이 아니어도 읽어야 한다.
change
CLAUDE_CODE_SESSION_ID=s2 git commit -q -m "docs" -m "Skipped-Verification: 문서만 바꿈" -m "Co-Authored-By: Claude <noreply@anthropic.com>"
ok "이유 뒤에 다른 문단이 있어도 이유를 읽는다" "$(tail -n 1 "$LOG" | cut -f3)" "skipped-with-reason"

# off
N=$(lines)
change
CLAUDE_CODE_SESSION_ID=s2 COMMIT_GATE=off git commit -q -m "off"
ok "off 는 표시만 한다" "$(stamp)/$(lines)" "none/$N"

# enforce
HEAD_BEFORE=$(git rev-parse HEAD)
change
CLAUDE_CODE_SESSION_ID=s4 COMMIT_GATE=enforce git commit -q -m "e1" 2>"$T/err.txt"
ok "enforce 는 첫 번째 commit 을 막는다" "$?/$([ "$(git rev-parse HEAD)" = "$HEAD_BEFORE" ] && echo 그대로)" "1/그대로"
ok "막을 때 방법을 알려 준다" "$(grep -c 'Skipped-Verification' "$T/err.txt")" "1"
CLAUDE_CODE_SESSION_ID=s4 COMMIT_GATE=enforce git commit -q -m "e2" 2>/dev/null
ok "enforce 는 두 번째 commit 을 막는다" "$?" "1"
CLAUDE_CODE_SESSION_ID=s4 COMMIT_GATE=enforce git commit -q -m "e3" 2>/dev/null
ok "두 번 막은 뒤의 commit 은 통과시킨다" "$?/$(tail -n 1 "$LOG" | cut -f3)" "0/allowed-after-blocks"
change
CLAUDE_CODE_SESSION_ID=s5 COMMIT_GATE=enforce git commit -q -m "docs" -m "Skipped-Verification: 문서만 바꿈" 2>/dev/null
ok "enforce 는 이유가 있는 commit 을 통과시킨다" "$?" "0"
change
CLAUDE_CODE_SESSION_ID=s1 COMMIT_GATE=enforce git commit -q -m "verified" 2>/dev/null
ok "enforce 는 검증한 세션의 commit 을 통과시킨다" "$?/$(stamp)" "0/code-review, verify"
change
N=$(lines)
CLAUDE_CODE_SESSION_ID=s1 COMMIT_GATE=enforce git commit -q -m "template" -m "Skipped-Verification: 템플릿만 바꿈" 2>/dev/null
ok "검증한 세션이라도 이유가 있는 commit 은 none 으로 표시한다" "$?/$(stamp)/$(($(lines) - N))/$(tail -n 1 "$LOG" | cut -f3)" "0/none/1/skipped-with-reason"
change
git commit -q -m "manual" -m "Skipped-Verification: 문서만 바꿈" -m "Verification: verify"
# commit 이 실패하면 앞 commit 의 표시를 읽게 된다. 종료 코드와 제목도 비교한다.
ok "세션 밖의 commit 도 이유가 있으면 none 으로 바꾼다" "$?/$(git log -1 --format=%s)/$(stamp)" "0/manual/none"

# Verification 줄은 메시지 전체에서 한 줄만 남는다. git interpret-trailers 의 replace 는 마지막 문단만 보고, 한 줄만 바꾸고,
# key 의 앞부분이 같은 줄(Verification-Steps)도 지웠다(2026-12-19, 실제 프로젝트의 리뷰가 찾음).
stamps() { git log -1 --format=%B | grep -ci '^verification:'; }
change
CLAUDE_CODE_SESSION_ID=s1 git commit -q -m "earlier" -m "Verification: forged" -m "Co-Authored-By: Claude <noreply@anthropic.com>"
ok "앞 문단의 Verification 줄을 지우고 세션의 값을 한 줄로 붙인다" "$?/$(git log -1 --format=%s)/$(stamps)/$(stamp)" "0/earlier/1/code-review, verify"
change
CLAUDE_CODE_SESSION_ID=s1 git commit -q -m "many" -m "Verification: a
verification: b
Verification-Steps: 화면을 열어 봄"
ok "여러 Verification 줄을 한 줄로 바꾸고 Verification-Steps 는 둔다" "$?/$(git log -1 --format=%s)/$(stamps)/$(stamp)/$(git log -1 --format=%B | grep -c '^Verification-Steps: 화면을 열어 봄$')" "0/many/1/code-review, verify/1"
change
git commit -q -m "human2" -m "Verification: manual" -m "Co-Authored-By: Someone <someone@example.invalid>"
ok "세션 밖의 commit 은 앞 문단의 값을 마지막 문단으로 옮긴다" "$?/$(git log -1 --format=%s)/$(stamps)/$(stamp)" "0/human2/1/manual"
change
git commit -q -m "human3" -m "Verification-Steps: 직접 실행"
ok "세션 밖의 commit 은 Verification-Steps 만 있으면 none 을 붙인다" "$?/$(git log -1 --format=%s)/$(stamp)" "0/human3/none"

# 한국어 제목. macOS 의 awk 는 UTF-8 환경에서 글자 중간을 잘라 멈췄고, hook 이 메시지를 통째로 지웠다(2026-12-19).
# 13번째 바이트가 한글의 중간에 오는 제목을 쓴다. LC_ALL 을 정해서 실행하는 환경과 관계없이 재현한다.
change
LC_ALL=en_US.UTF-8 git commit -q -m "chore(ci): 코드 리뷰를 바꾼다" -m "본문의 첫 줄" 2>/dev/null
ok "세션 밖의 commit 은 한국어 제목과 본문을 그대로 둔다" "$?/$(git log -1 --format=%s)/$(git log -1 --format=%B | grep -c '^본문의 첫 줄$')/$(stamp)" "0/chore(ci): 코드 리뷰를 바꾼다/1/none"
change
CLAUDE_CODE_SESSION_ID=s1 LC_ALL=en_US.UTF-8 git commit -q -m "fix(a): 한글 제목" -m "Skipped-Verification: 문서만 바꿈" 2>/dev/null
ok "세션의 commit 도 한국어 제목과 이유를 그대로 둔다" "$?/$(git log -1 --format=%s)/$(git log -1 --format=%B | grep -c '^Skipped-Verification: 문서만 바꿈$')/$(stamp)" "0/fix(a): 한글 제목/1/none"

# 편집기로 쓰는 메시지
HEAD_BEFORE=$(git rev-parse HEAD)
change
GIT_EDITOR=true git commit -q 2>/dev/null
ok "빈 메시지의 commit 은 취소된다" "$([ "$(git rev-parse HEAD)" = "$HEAD_BEFORE" ] && echo 취소)" "취소"
printf '<label>: <title>\n\n# 설명\n' >"$T/template.txt"
git config commit.template "$T/template.txt"
GIT_EDITOR=true git commit -q 2>/dev/null
ok "템플릿을 고치지 않은 commit 은 취소된다" "$([ "$(git rev-parse HEAD)" = "$HEAD_BEFORE" ] && echo 취소)" "취소"
git config --unset commit.template
cat >"$T/editor.sh" <<'EOF'
#!/bin/sh
{ echo "editor subject"; echo; echo "body"; cat "$1"; } > "$1.new" && mv "$1.new" "$1"
EOF
chmod +x "$T/editor.sh"
GIT_EDITOR="$T/editor.sh" git commit -q -v
ok "commit -v 에서도 표시가 남는다" "$(git log -1 --format=%s)/$(stamp)/$(git log -1 --format=%B | grep -c '^diff --git')" "editor subject/none/0"
CLAUDE_CODE_SESSION_ID=s1 git commit -q --amend --no-edit
ok "amend 는 표시를 하나로 바꾼다" "$(git log -1 --format=%B | grep -c '^Verification:')/$(stamp)" "1/code-review, verify"

# 이미 있는 commit 을 다시 적용하는 commit. TBD 의 release 브랜치는 trunk 의 commit 을 cherry-pick 으로 받는다.
# 충돌이 있으면 git 이 hook 을 실행한다. 그때도 막지 않고 원래 표시를 둔다.
echo base >c.txt && git add c.txt && git commit -q -m "c base"
git switch -q -c side
echo side >c.txt && git commit -q -am "c side"
git switch -q main
echo main >c.txt && git commit -q -am "c main" -m "Verification: verify"
git switch -q side
git cherry-pick -x main >/dev/null 2>&1
echo main >c.txt && git add c.txt
CLAUDE_CODE_SESSION_ID=s6 COMMIT_GATE=enforce GIT_EDITOR=true git cherry-pick --continue >/dev/null 2>&1
ok "충돌을 푼 cherry-pick 은 막지 않고 원래 표시를 둔다" "$?/$(stamp)/$(git rev-parse -q --verify CHERRY_PICK_HEAD >/dev/null && echo 진행 중 || echo 끝남)" "0/verify/끝남"
CLAUDE_CODE_SESSION_ID=s7 COMMIT_GATE=enforce GIT_SEQUENCE_EDITOR="sed -i.bak 1s/^pick/reword/" GIT_EDITOR=true git rebase -q -i HEAD~1 >/dev/null 2>&1
ok "rebase -i 의 reword 는 막지 않는다" "$?/$(stamp)/$([ -d .git/rebase-merge ] && echo 진행 중 || echo 끝남)" "0/verify/끝남"
git switch -q main
git switch -q -c sq
change && git commit -q -m "sq1"
git switch -q main
git merge -q --squash sq >/dev/null 2>&1
CLAUDE_CODE_SESSION_ID=s8 COMMIT_GATE=enforce git commit -q -m "squash" 2>/dev/null
ok "merge --squash 뒤의 commit 은 막지 않고 세션의 값으로 표시한다" "$?/$(stamp)" "0/none"

echo "결과: PASS $PASS, FAIL $FAIL"
[ "$FAIL" -eq 0 ]
