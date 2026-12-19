#!/bin/bash
# preflight.sh: 프로젝트의 조건과 플레이북 6.4 의 단계별 상태를 출력한다. 아무것도 바꾸지 않는다.
#
# 이 스크립트가 있는 이유:
#   설정은 한 번에 끝나지 않는다. 계층 1 의 확인은 새 세션이 필요하고(1.3),
#   토큰과 merge 는 사람이 한다(3.2, 5.3). 그래서 스킬을 다시 실행할 때마다 "어디까지 됐는가"를 파일로 다시 읽는다.
#   플레이북의 표준은 비공개 + GitHub Free 다. 조건이 다르면(공개 저장소, ruleset, default branch 이름, 다른 hook 도구)
#   읽어야 할 "예외"가 달라진다. 그 조건도 여기서 한 번에 모은다.
#
# 사용법 (프로젝트의 저장소 안에서 실행한다):
#   preflight.sh             GitHub 의 상태(공개 여부, ruleset, secret 이름)도 gh 로 읽는다.
#   preflight.sh --offline   gh 를 부르지 않는다.
#
# "같음/다름"은 템플릿과 비교한 결과다. REVIEW.md, risk-paths, merge-gate.sh, claude-code-review.yml 은
# 프로젝트에 맞게 고치는 파일이라서 "다름"이 정상일 수 있다.
# "원격"은 마지막 fetch 때의 origin/<default branch> 를 본다. 최신으로 보려면 먼저 git fetch origin 을 실행한다.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
TPL="$HERE/../playbook/templates"
OFFLINE=0
[ "${1:-}" = "--offline" ] && OFFLINE=1

ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || {
  echo "git 저장소: 아님"
  echo "→ 플레이북의 장치(턴 종료 hook, commit gate, CI)는 git 을 씁니다. 저장소를 만들지 사용자에게 물으세요."
  exit 0
}
cd "$ROOT" || exit 1

have() { command -v "$1" >/dev/null 2>&1; }
# cmp_tpl <경로>: 템플릿과 비교한다.
# 둘째 인자는 템플릿의 경로다. 프로젝트의 경로와 다를 때만 쓴다(install.sh 의 src_of).
cmp_tpl() {
  if [ ! -e "$1" ]; then echo "없음"; elif cmp -s "$TPL/${2:-$1}" "$1"; then echo "같음"; else echo "다름"; fi
}
exec_bit() { if [ -e "$1" ] && [ ! -x "$1" ]; then echo ", 실행 권한 없음"; fi; }
DEF=""
on_remote() {
  [ -n "$DEF" ] || { echo "원격 모름"; return; }
  if git cat-file -e "origin/$DEF:$1" 2>/dev/null; then echo "원격 있음"; else echo "원격 없음"; fi
}

echo "== 환경"
echo "저장소 루트: $ROOT"
BRANCH=$(git symbolic-ref -q --short HEAD 2>/dev/null || echo "(detached)")
echo "지금 브랜치: $BRANCH"
echo "commit 하지 않은 변경: $(git status --porcelain 2>/dev/null | wc -l | tr -d ' ')개 항목 (git status 의 줄 수. 추적하지 않는 폴더는 한 줄입니다)"

ORIGIN=$(git remote get-url origin 2>/dev/null || true)
if [ -z "$ORIGIN" ]; then
  echo "origin: 없음  → 계층 2–5 는 GitHub 원격이 필요합니다. /security-review 와 REVIEW.md 도 origin 을 씁니다(1.4, 1.5 의 예외)."
else
  echo "origin: $ORIGIN"
  case "$ORIGIN" in
    *github.com*) echo "GitHub: 예" ;;
    *)
      # SSH 별칭(git@gh-personal:o/r.git)은 주소에 github.com 이 없다. gh 가 저장소를 읽으면 GitHub 다.
      if [ "$OFFLINE" -eq 0 ] && have gh && gh repo view --json name >/dev/null 2>&1; then echo "GitHub: 예"
      else echo "GitHub: 아니오  → 계층 2–5 의 workflow 는 GitHub Actions 입니다. 플레이북의 전제(D0-1)와 다릅니다."
      fi
      ;;
  esac
fi

DEF=$(git symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##')
if [ -n "$DEF" ]; then
  echo "origin/HEAD: 있음 (default branch: $DEF)"
  [ "$DEF" = main ] || echo "→ default branch 가 main 이 아닙니다. deny 규칙의 이름을 바꿉니다(D5-12). merge-settings.sh 가 바꿉니다."
else
  echo "origin/HEAD: 없음  → 6.4 의 1번(git remote set-head origin -a)"
fi

# 플레이북은 TBD 를 다룬다(머리말의 "브랜치 방식"). 장치가 default branch 하나를 기준으로 들어간다.
# Git Flow 의 통합 브랜치(develop)가 있으면 TBD 로 옮길 때 deny 규칙과 CLAUDE.md 를 다시 맞춰야 한다. 그래서 시작 전에 알린다.
GF=""
case "$DEF" in develop | development | dev) GF="default branch 가 '$DEF' 입니다" ;; esac
if [ -z "$GF" ]; then
  if git show-ref -q --verify refs/remotes/origin/develop 2>/dev/null; then GF="원격에 develop 브랜치가 있습니다"
  elif git show-ref -q --verify refs/heads/develop 2>/dev/null; then GF="로컬에 develop 브랜치가 있습니다"
  fi
fi
if [ -n "$GF" ]; then
  echo "브랜치 방식: Git Flow 로 보입니다($GF).  → 플레이북은 TBD 를 다룹니다. SKILL.md 의 준비 3번대로 사용자에게 묻습니다."
else
  echo "브랜치 방식: develop 브랜치 없음"
fi
# 설정 전에 자른 release 브랜치에는 ci.yml 이 없다. 그 브랜치로 가는 cherry-pick PR 은 필수 CI 가 없어서 merge-pr.sh 가 막는다.
# 급한 hotfix 때 처음 알게 되지 않도록 여기서 알린다.
HAS_RELEASE=$(git for-each-ref --count=1 --format=x 'refs/remotes/origin/release' 'refs/remotes/origin/releases' 2>/dev/null)
if [ -n "$HAS_RELEASE" ]; then
  # 출시 브랜치를 쓰는데 pre-push hook 이 출시 브랜치를 막지 않으면, PR 없이 들어간 커밋이 trunk 에 없는 채로 남는다(trunk-based-rules.md 13절 1번).
  RB=$(sed -n "s/^RELEASE_BRANCHES='\(.*\)'$/\1/p" .githooks/pre-push 2>/dev/null | head -n 1)
  if [ -f .githooks/pre-push ]; then
    echo "출시 브랜치: 있음. pre-push 의 RELEASE_BRANCHES: ${RB:-빈 값}$([ -n "$RB" ] || echo "  → 출시 브랜치로의 직접 push 를 막지 않습니다. trunk-based-rules.md 13절 1번을 사용자에게 알리세요.")"
  else
    echo "출시 브랜치: 있음. .githooks/pre-push 없음"
  fi
fi
git for-each-ref --format='%(refname)' 'refs/remotes/origin/release' 'refs/remotes/origin/releases' 2>/dev/null | while IFS= read -r ref; do
  git cat-file -e "$ref:.github/workflows/ci.yml" 2>/dev/null ||
    echo "release 브랜치: ${ref#refs/remotes/} 에 ci.yml 이 없습니다.  → 그 브랜치로 가는 PR 은 merge-pr.sh 가 막습니다. trunk-based-rules.md 의 13절 4번을 사용자에게 알리세요."
done

if have jq; then echo "jq: 있음"; else echo "jq: 없음  → hook 스크립트와 merge-settings.sh 가 씁니다(1.2 의 설정 절차 1번)."; fi
GITV=$(git version | sed 's/[^0-9]*\([0-9][0-9]*\.[0-9][0-9]*\).*/\1/')
echo "git: $GITV  (commit gate 는 2.31 이상이 필요합니다. 1.6)"
if have claude; then echo "Claude Code: $(claude --version 2>/dev/null | head -n 1)"; else echo "Claude Code: PATH 에 없음"; fi

HP=$(git config --get core.hooksPath 2>/dev/null || true)
echo "core.hooksPath: ${HP:-설정 안 됨}"
# core.hooksPath 가 없는 폴더를 가리키면 git 은 오류 없이 hook 을 하나도 실행하지 않는다.
# 실제 프로젝트(2026-12-10)에서 저장소를 옮긴 뒤에 옛 절대 경로(<옛 위치>/.git/hooks)가 남아서 lefthook 이 조용히 멈춰 있었다.
# 값만 출력하면 이 상태를 놓친다. 그래서 git 과 같은 방법으로 경로를 풀어서 폴더가 있는지 본다.
# git 은 이 값의 ~/ 를 홈 폴더로 풀고, 상대 경로는 hook 이 실행되는 폴더(작업 트리의 루트)를 기준으로 본다(git-config 문서).
HPSTAT=""
if [ -n "$HP" ]; then
  case "$HP" in
    "~/"*) HPABS="$HOME/${HP#\~/}" ;;
    /*) HPABS=$HP ;;
    *) HPABS="$ROOT/$HP" ;;
  esac
  COMMON=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)
  if [ ! -d "$HPABS" ]; then
    HPSTAT=" (폴더 없음)"
    echo "→ 경고: core.hooksPath 가 가리키는 폴더가 없습니다($HPABS). git 은 오류 없이 git hook 을 하나도 실행하지 않습니다. husky, lefthook 의 hook 도 실행되지 않습니다. 저장소를 옮긴 뒤에 남은 옛 경로일 수 있습니다. 1.6 의 예외를 읽고 사용자에게 알리세요."
  else
    case "$HP" in
      /* | "~/"*)
        # 이 저장소(작업 트리, 또는 worktree 가 함께 쓰는 git 폴더) 밖의 절대 경로는 저장소를 옮기거나 다시 clone 하면 맞지 않는다.
        REAL=$(cd "$HPABS" && pwd -P)
        case "$REAL/" in
          "$ROOT"/* | "${COMMON:-$ROOT}"/*) ;;
          *)
            HPSTAT=" (저장소 밖의 절대 경로)"
            echo "→ 참고: core.hooksPath 가 저장소 밖의 절대 경로입니다($REAL). 저장소를 옮기거나 다시 clone 하면 hook 이 실행되지 않습니다. 1.6 의 예외를 읽으세요."
            ;;
        esac
        ;;
    esac
  fi
fi
# core.hooksPath 를 .githooks 로 바꾸면 아래 도구와 .git/hooks/ 의 hook 이 오류 없이 멈춘다. 그래서 바꾸기 전에 알린다.
[ -d .husky ] && echo "→ husky 가 있습니다. 1.6 의 예외(다른 도구가 git hook 을 관리하는 프로젝트)를 읽으세요."
for f in lefthook.* .lefthook.* .config/lefthook.*; do
  case "$f" in *.yml | *.yaml | *.toml | *.json | *.jsonc) ;; *) continue ;; esac
  [ -f "$f" ] && { echo "→ lefthook 이 있습니다($f). 1.6 의 예외를 읽으세요."; break; }
done
for f in .pre-commit-config.yaml .pre-commit-config.yml; do
  [ -f "$f" ] && { echo "→ pre-commit 프레임워크가 있습니다($f). 1.6 의 예외(다른 도구가 git hook 을 관리하는 프로젝트)를 읽으세요."; break; }
done
if [ -z "$HP" ]; then
  GH=""
  for f in "$(git rev-parse --git-common-dir)"/hooks/*; do
    case "$f" in *.sample) continue ;; esac
    [ -f "$f" ] && [ -x "$f" ] && GH="$GH $(basename "$f")"
  done
  [ -n "$GH" ] && echo "→ .git/hooks/ 에 실행되는 hook 이 있습니다:$GH. core.hooksPath 를 바꾸면 실행되지 않습니다. 1.6 의 예외를 읽으세요."
fi
# .claude/ 가 gitignore 되어 있으면 파일은 있어도 설정 PR 에 들어가지 않는다. commit 할 때 처음 드러나지 않게 여기서 알린다.
IGN=""
for f in .claude/settings.json .claude/hooks/post-edit.sh .claude/skills/verify/SKILL.md; do
  git check-ignore -q "$f" 2>/dev/null && IGN="$IGN $f"
done
[ -n "$IGN" ] && echo "→ .gitignore 가 설정 파일을 제외합니다:$IGN. 설정 PR 에 들어가지 않습니다. .gitignore 를 고칠지 사용자에게 물으세요."
if grep -qs 'filter=lfs' .gitattributes 2>/dev/null; then echo "→ Git LFS 를 씁니다. 1.6 의 예외(Git LFS)를 읽으세요."; fi
ls -d .claude/skills/run-* >/dev/null 2>&1 && echo "→ run-<name> 레시피가 있습니다. 1.3 의 예외를 읽으세요."
# Claude Code 의 commit 직전 지시와 1.6 의 기록 hook 은 이름이 verify 인 skill 만 본다.
# 실제 프로젝트(2026-12-10)에 verify-<프로젝트> 라는 검증 skill 이 이미 있었다. 이름을 모르면 같은 절차를 verify 에 다시 쓰게 된다.
VOTHER=""
for d in .claude/skills/*verif*/; do
  [ -d "$d" ] || continue
  n=$(basename "$d")
  [ "$n" = verify ] && continue
  VOTHER="$VOTHER $n"
done
[ -n "$VOTHER" ] && echo "→ 이름이 verify 가 아닌 검증 skill 이 있습니다:$VOTHER. commit 직전 지시와 기록 hook 은 verify 라는 이름만 봅니다. 1.3 의 예외를 읽으세요. verify 가 그 skill 을 부르게 씁니다."

if [ "$OFFLINE" -eq 0 ] && have gh && [ -n "$ORIGIN" ]; then
  if INFO=$(gh repo view --json nameWithOwner,visibility,isInOrganization,defaultBranchRef,hasIssuesEnabled --jq '[.nameWithOwner, .visibility, (.isInOrganization|tostring), .defaultBranchRef.name, (.hasIssuesEnabled|tostring)] | @tsv' 2>/dev/null); then
    REPO=$(printf '%s' "$INFO" | cut -f1)
    echo "GitHub 저장소: $REPO"
    echo "공개 여부: $(printf '%s' "$INFO" | cut -f2)"
    echo "조직 소유: $(printf '%s' "$INFO" | cut -f3)"
    GHDEF=$(printf '%s' "$INFO" | cut -f4)
    echo "GitHub 의 default branch: ${GHDEF:-(없음. 빈 저장소입니다. 첫 push 가 정합니다.)}"
    case "$GHDEF" in
      "" | main | master) ;;
      *) echo "→ default branch 가 main 도 master 도 아닙니다. trunk-ci.yml 의 on.push.branches 에 '$GHDEF' 를 더하세요(플레이북 2.5)." ;;
    esac
    # trunk-ci.yml 은 merge 뒤 trunk 의 CI 실패를 issue 로 알린다(플레이북 2.5).
    [ "$(printf '%s' "$INFO" | cut -f5)" = false ] && echo "→ 저장소의 Issues 가 꺼져 있습니다. trunk-ci 가 실패를 issue 로 알리지 못합니다. 사용자에게 알리세요(플레이북 2.5)."
    # 비공개 + GitHub Free 에서는 ruleset API 가 403 을 돌려준다(플레이북 2.2 의 테스트).
    if RS=$(gh api "repos/$REPO/rulesets" 2>&1); then
      echo "ruleset: 쓸 수 있음 (지금 $(printf '%s' "$RS" | jq 'length' 2>/dev/null || echo '?')개)  → 6.4 의 '선택' 단계를 사용자에게 알리세요(2.2, 5.6)."
      # 설정 PR 은 risk, security-review, label 이 실패한 채로 merge 한다(6.4). risk, security-review 가 required check 이면 merge 가 막힌다(5.6). label 은 required check 가 될 수 없다.
      GDEF=$(printf '%s' "$INFO" | cut -f4)
      if RULES=$(gh api "repos/$REPO/rules/branches/$GDEF" --jq '[([.[] | select(.type == "pull_request")] | length | tostring), ([.[] | select(.type == "required_status_checks") | .parameters.required_status_checks[].context | select(. == "risk" or . == "security-review")] | unique | join(", "))] | join("|")' 2>/dev/null); then
        # pull_request 규칙이 있으면 GitHub 가 default branch 로의 push 를 막는다. 스킬은 push 를 막는 방법을 묻지 않는다(D5-13).
        if [ "${RULES%%|*}" != 0 ]; then echo "default branch 의 pull_request 규칙: 있음"; else echo "default branch 의 pull_request 규칙: 없음"; fi
        [ -z "${RULES#*|}" ] || echo "→ default branch '$GDEF' 의 required check 에 ${RULES#*|} 가 있습니다. 설정 PR 의 merge 가 막힙니다. 5.6 의 'AI 리뷰를 받을 수 없는 PR' 을 읽고 사용자와 먼저 정하세요."
      else
        echo "default branch 의 pull_request 규칙: 확인하지 못함"
      fi
    else
      case "$RS" in
        *403* | *Upgrade*) echo "ruleset: 쓸 수 없음 (비공개 + GitHub Free 로 보입니다. 플레이북의 표준 조건입니다.)" ;;
        *) echo "ruleset: 확인하지 못함" ;;
      esac
    fi
    # 출시 브랜치를 쓰면 cherry-pick.sh 가 squash 커밋의 "(cherry picked from commit …)" 줄로 넣은 수정을 찾는다.
    # 기본 메시지가 commit details 를 넣지 않으면 그 줄이 사라져서, 넣은 수정을 넣지 않았다고 판정한다(trunk-based-rules.md 5절).
    if [ -n "$HAS_RELEASE" ]; then
      SQ=$(gh api "repos/$REPO" --jq '"\(.squash_merge_commit_title // "?") \(.squash_merge_commit_message // "?")"' 2>/dev/null || echo "? ?")
      case "$SQ" in
        *" COMMIT_MESSAGES") echo "squash 기본 메시지: $SQ" ;;
        *"?"*) echo "squash 기본 메시지: 확인하지 못함 (admin 권한이 없으면 값이 보이지 않을 수 있습니다)" ;;
        *) echo "squash 기본 메시지: $SQ  → 출시 브랜치를 씁니다. 'Pull request title and commit details'(PR_TITLE, COMMIT_MESSAGES)가 아니면 cherry-pick.sh 가 넣은 수정을 찾지 못합니다. trunk-based-rules.md 5절을 사용자에게 알리세요." ;;
      esac
    fi
    if SECRETS=$(gh secret list --repo "$REPO" 2>/dev/null); then
      # 이름이 같은 secret 만 본다. CLAUDE_CODE_OAUTH_TOKEN_OLD 같은 이름은 맞지 않게 한다.
      if printf '%s\n' "$SECRETS" | grep -qE '^CLAUDE_CODE_OAUTH_TOKEN([[:space:]]|$)'; then
        echo "secret CLAUDE_CODE_OAUTH_TOKEN: 이름이 있음 (값이 비어 있어도 이름은 보입니다. 3.2 의 '인증 오류의 뜻')"
      else
        echo "secret CLAUDE_CODE_OAUTH_TOKEN: 없음  → 3.2 의 1–3번은 사용자가 합니다."
      fi
    else
      echo "secret: 확인하지 못함"
    fi
  else
    # GitHub 가 아닌 원격에서는 gh 의 인증과 관계없이 실패한다. 그때 인증을 확인하라고 하면 원인을 잘못 짚는다.
    case "$ORIGIN" in
      *github.com*) echo "GitHub 저장소: gh 로 읽지 못했습니다(gh auth status 를 확인하세요)." ;;
      *) echo "GitHub 저장소: gh 로 읽지 못했습니다(origin 이 GitHub 가 아니면 정상입니다)." ;;
    esac
  fi
elif [ "$OFFLINE" -eq 0 ] && ! have gh; then
  echo "gh: 없음  → 계층 2–5 의 스크립트(merge-gate.sh, merge-pr.sh)와 PR 작성이 gh 를 씁니다."
fi

echo
echo "== 6.4 의 단계별 상태"

echo "[1] origin/HEAD: $([ -n "$DEF" ] && echo 있음 || echo 없음)"

if [ -e scripts/check.sh ]; then C="있음$(exec_bit scripts/check.sh)"; else C="없음"; fi
echo "[2] scripts/check.sh: $C | scripts/check-contract-test.sh: $(cmp_tpl scripts/check-contract-test.sh) | CLAUDE.md 의 '명령' 절: $(grep -qs '^## 명령' CLAUDE.md && echo 있음 || echo 없음)"

if [ -f .claude/settings.json ] && have jq; then
  B=${DEF:-main}
  # hook 은 이벤트, matcher, command 를 묶어서 센다. 템플릿의 두 등록(UserPromptExpansion, PostToolUse 의 Skill)이 같은 command 를 쓴다.
  COUNTS=$(jq -r --slurpfile tpl "$TPL/.claude/settings.json" --arg b "$B" '
    def triples: [ (.hooks // {}) | to_entries[] | .key as $e | .value[]? | (.matcher // "") as $m | .hooks[]? | [$e, $m, .command] ];
    ($tpl[0] | .permissions.deny |= map(if startswith("Bash(git push") then sub("main"; $b) else . end)) as $t
    | triples as $have
    | ($t | triples) as $want
    | (.permissions.deny // []) as $d
    | "hook \([ $want[] | select(. as $c | any($have[]; . == $c)) ] | length)/\($want | length), deny \([ $t.permissions.deny[] | select(. as $r | $d | index($r)) ] | length)/\($t.permissions.deny | length)"
  ' .claude/settings.json 2>/dev/null) || COUNTS="JSON 으로 읽지 못함"
  [ -n "$COUNTS" ] || COUNTS="빈 파일"
  if [ -n "$DEF" ]; then
    echo "[3] .claude/settings.json: $COUNTS (deny 는 default branch '$B' 기준)"
  else
    # origin/HEAD 가 없으면 default branch 를 모른다. main 으로 센 값을 사실처럼 보이지 않게 한다.
    echo "[3] .claude/settings.json: $COUNTS (origin/HEAD 가 없어서 deny 를 'main' 으로 가정하고 셌습니다. 1번을 실행한 뒤에 다시 보세요.)"
  fi
elif [ -f .claude/settings.json ]; then
  echo "[3] .claude/settings.json: 있음 (jq 가 없어서 세지 못함)"
else
  echo "[3] .claude/settings.json: 없음"
fi

echo "[4] .claude/hooks/post-edit.sh: $(cmp_tpl .claude/hooks/post-edit.sh)$(exec_bit .claude/hooks/post-edit.sh) | stop-check.sh: $(cmp_tpl .claude/hooks/stop-check.sh)$(exec_bit .claude/hooks/stop-check.sh)"

S5=""
for h in "commit" "push 전 절차" "PR 작성" "리뷰 규칙"; do
  if grep -qs "^## $h" CLAUDE.md; then S5="$S5 '$h' 있음,"; else S5="$S5 '$h' 없음,"; fi
done
echo "[5] CLAUDE.md 의 절:${S5%,}$([ -f CLAUDE.md ] && echo " ($(wc -l <CLAUDE.md | tr -d ' ')줄)" || echo " (CLAUDE.md 없음)") | skill before-push: $(cmp_tpl .claude/skills/before-push/SKILL.md skills/before-push.md) | skill pr-work: $(cmp_tpl .claude/skills/pr-work/SKILL.md skills/pr-work.md) | skill review-rules: $(cmp_tpl .claude/skills/review-rules/SKILL.md skills/review-rules.md)"
# 1.3 까지의 템플릿은 두 절차를 CLAUDE.md 에 뒀다. 그 절이 남아 있으면 skill 과 절차가 두 벌이 된다.
if grep -qsE '^1\. `/simplify`|^  - 라벨 맞추기:' CLAUDE.md; then
  echo "    → CLAUDE.md 에 옛 절차가 있습니다. SKILL.md 의 '이미 설정된 저장소' 에 있는 '템플릿을 새 판으로 바꾸기' 를 따르세요."
fi

V=.claude/skills/verify/SKILL.md
if [ -f "$V" ]; then
  TRACK=$(git ls-files --error-unmatch "$V" >/dev/null 2>&1 && echo "commit 됨" || echo "commit 안 됨")
  echo "[6] $V: 있음 ($TRACK)"
else
  echo "[6] $V: 없음"
fi
echo "[7] push 전 절차의 실행: 파일로 알 수 없습니다. 스킬의 '계층 1 확인'(scripts/check-layer1.sh)에서 실행해서 확인합니다(절차는 1.4 의 설정 절차)."
echo "[8] REVIEW.md: $(cmp_tpl REVIEW.md) ($(on_remote REVIEW.md))"

MODE=$(sed -n 's/^DEFAULT_MODE=//p' .githooks/commit-msg 2>/dev/null | head -n 1)
echo "[9] .claude/hooks/record-check.sh: $(cmp_tpl .claude/hooks/record-check.sh)$(exec_bit .claude/hooks/record-check.sh) | .githooks/commit-msg: $(cmp_tpl .githooks/commit-msg)$(exec_bit .githooks/commit-msg)${MODE:+ (DEFAULT_MODE=$MODE)} | scripts/commit-gate-test.sh: $(cmp_tpl scripts/commit-gate-test.sh) | .githooks/pre-push(D5-13 에서 hook 으로 정한 저장소만): $(cmp_tpl .githooks/pre-push)$(exec_bit .githooks/pre-push) | scripts/push-guard-test.sh: $(cmp_tpl scripts/push-guard-test.sh) | core.hooksPath: ${HP:-설정 안 됨}${HPSTAT}"

A=.github/actions/setup/action.yml
echo "[10] .github/workflows/ci.yml: $(cmp_tpl .github/workflows/ci.yml) ($(on_remote .github/workflows/ci.yml)) | $A: $([ -f "$A" ] && echo "있음 ($(on_remote "$A"))" || echo 없음)"
echo "[10] .github/workflows/trunk-ci.yml: $(cmp_tpl .github/workflows/trunk-ci.yml) ($(on_remote .github/workflows/trunk-ci.yml))"
echo "[11] .github/pull_request_template.md: $(cmp_tpl .github/pull_request_template.md) ($(on_remote .github/pull_request_template.md))"
echo "[12] PR 을 여는 절차의 실행: 파일로 알 수 없습니다. PR 의 본문으로 확인합니다(2.4 의 설정 절차)."
echo "[13] .github/workflows/claude-code-review.yml: $(cmp_tpl .github/workflows/claude-code-review.yml) ($(on_remote .github/workflows/claude-code-review.yml))"
echo "[14] .github/workflows/claude-security-review.yml: $(cmp_tpl .github/workflows/claude-security-review.yml) ($(on_remote .github/workflows/claude-security-review.yml))"
echo "[15] scripts/merge-pr.sh: $(cmp_tpl scripts/merge-pr.sh)$(exec_bit scripts/merge-pr.sh) | scripts/merge-gate.sh: $(cmp_tpl scripts/merge-gate.sh)$(exec_bit scripts/merge-gate.sh) ($(on_remote scripts/merge-gate.sh))"
# 출시 브랜치를 쓰는 프로젝트만 넣는 파일이다. 쓰지 않는 프로젝트에 "없음"이라고만 알리면 빠뜨린 파일로 읽힌다.
# 출시 방법은 프로젝트의 CLAUDE.md 의 "출시 방법:" 줄에 있다(trunk-based-rules.md 3절).
RM=$(sed -n 's/^.*출시 방법: *//p' CLAUDE.md 2>/dev/null | head -n 1)
CP="scripts/cherry-pick.sh: $(cmp_tpl scripts/cherry-pick.sh)$(exec_bit scripts/cherry-pick.sh) ($(on_remote scripts/cherry-pick.sh)) | scripts/cherry-pick-test.sh: $(cmp_tpl scripts/cherry-pick-test.sh)"
case "$RM" in
  "Release from trunk"*)
    if [ -e scripts/cherry-pick.sh ] || [ -e scripts/cherry-pick-test.sh ]; then
      echo "[15] 출시 브랜치용: $CP  → 출시 방법이 Release from trunk 입니다. 쓰지 않는 파일입니다. 지울지 사용자에게 물으세요."
    else
      echo "[15] 출시 브랜치용: 넣지 않음 (출시 방법: Release from trunk)"
    fi ;;
  *) echo "[15] 출시 브랜치용(Branch for release 를 고른 프로젝트만): $CP" ;;
esac
if [ -f .github/risk-paths ]; then
  R="$(cmp_tpl .github/risk-paths), high $(grep -c '^high ' .github/risk-paths)줄, medium $(grep -c '^medium ' .github/risk-paths)줄 ($(on_remote .github/risk-paths))"
else
  R="없음"
fi
echo "[16] .github/risk-paths: $R | .github/workflows/merge-gate.yml: $(cmp_tpl .github/workflows/merge-gate.yml) ($(on_remote .github/workflows/merge-gate.yml))"
