#!/bin/bash
# install.sh: 플레이북의 templates/ 파일을 프로젝트의 같은 경로로 복사한다. skill 은 src_of 가 경로를 바꾼다.
#
# 플레이북 6.4 는 "templates/ 의 파일은 프로젝트의 같은 경로로 복사하세요"라고 쓴다.
# 손으로 복사하면 경로, 실행 권한, 이미 있는 파일의 덮어쓰기에서 실수가 난다. 그래서 묶음 이름으로 복사한다.
# 이미 있고 내용이 다른 파일은 덮어쓰지 않는다. 프로젝트가 고친 파일(REVIEW.md, risk-paths, merge-gate.sh 등)일 수 있다.
#
# 사용법 (프로젝트의 저장소 안에서 실행한다):
#   install.sh list                 묶음과 파일의 목록
#   install.sh <묶음>...            복사한다. 내용이 다른 기존 파일은 그대로 두고 종료 코드 3 으로 끝난다.
#   install.sh --force <묶음>...    내용이 다른 기존 파일도 템플릿으로 덮어쓴다. 덮어쓰기 전에 diff 를 읽는다.
#
# 묶음 (괄호는 6.4 의 번호):
#   contract-test (2)   hooks (4)   procedures (5)   review-md (8)   commit-gate (9)   push-guard (9, D5-13)   ci (10)   pr-template (11)
#   code-review (13)    security-review (14)        merge-scripts (15)          risk (16)
#   release-branch (15, 출시 브랜치를 쓰는 프로젝트만)
#
# 이 스크립트가 복사하지 않는 것:
#   .claude/settings.json   merge-settings.sh 가 합친다 (3).
#   CLAUDE.md               프로젝트의 파일에 절을 합친다 (2, 5).
#   .claude/skills/verify/  프로젝트마다 쓴다 (6).
#   templates/reference/    예시다. 복사하지 않는다.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
TPL="$HERE/../playbook/templates"

# src_of <프로젝트의 경로>: 템플릿 원본의 경로.
# skill 만 경로가 다르다. 원본을 .claude/skills/<이름>/SKILL.md 로 두면, 플레이북의 파일을 읽는 세션이 그 skill 을 자기 것으로 불러온다.
src_of() {
  case "$1" in
    .claude/skills/*/SKILL.md) n=${1#.claude/skills/}; echo "$TPL/skills/${n%/SKILL.md}.md" ;;
    *) echo "$TPL/$1" ;;
  esac
}

files_of() {
  case "$1" in
    contract-test) echo "scripts/check-contract-test.sh" ;;
    hooks) echo ".claude/hooks/post-edit.sh .claude/hooks/stop-check.sh" ;;
    procedures) echo ".claude/skills/before-push/SKILL.md .claude/skills/pr-work/SKILL.md .claude/skills/review-rules/SKILL.md" ;;
    review-md) echo "REVIEW.md" ;;
    commit-gate) echo ".claude/hooks/record-check.sh .githooks/commit-msg scripts/commit-gate-test.sh" ;;
    push-guard) echo ".githooks/pre-push scripts/push-guard-test.sh" ;;
    ci) echo ".github/workflows/ci.yml .github/workflows/trunk-ci.yml" ;;
    pr-template) echo ".github/pull_request_template.md" ;;
    code-review) echo ".github/workflows/claude-code-review.yml" ;;
    security-review) echo ".github/workflows/claude-security-review.yml" ;;
    merge-scripts) echo "scripts/merge-pr.sh scripts/merge-gate.sh" ;;
    # trunk 에서 바로 출시하는 프로젝트에 넣으면 쓰지 않는 절차가 남는다. 그래서 merge-scripts 와 나눈다(trunk-based-rules.md 3절).
    release-branch) echo "scripts/cherry-pick.sh scripts/cherry-pick-test.sh" ;;
    risk) echo ".github/risk-paths .github/workflows/merge-gate.yml" ;;
    *) return 1 ;;
  esac
}
GROUPS_ALL="contract-test hooks procedures review-md commit-gate push-guard ci pr-template code-review security-review merge-scripts release-branch risk"

usage() {
  sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//' >&2
  exit 64
}

FORCE=0
if [ "${1:-}" = "--force" ]; then
  FORCE=1
  shift
fi
[ $# -gt 0 ] || usage

if [ "$1" = "list" ]; then
  for g in $GROUPS_ALL; do printf '%-16s %s\n' "$g" "$(files_of "$g")"; done
  exit 0
fi

for g in "$@"; do
  files_of "$g" >/dev/null || { echo "install.sh: 모르는 묶음: $g" >&2; usage; }
done

ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "install.sh: git 저장소 안에서 실행하세요." >&2; exit 1; }
cd "$ROOT" || exit 1

differs=0
for g in "$@"; do
  for f in $(files_of "$g"); do
    src=$(src_of "$f")
    [ -f "$src" ] || { echo "install.sh: 템플릿이 없습니다: $src" >&2; exit 1; }
    keep=0
    if [ ! -e "$f" ]; then
      mkdir -p "$(dirname "$f")" && cp "$src" "$f" || exit 1
      echo "복사    $f"
    elif cmp -s "$src" "$f"; then
      echo "같음    $f"
    elif [ "$FORCE" -eq 1 ]; then
      cp "$src" "$f" || exit 1
      echo "덮어씀  $f"
    else
      echo "다름    $f  (그대로 뒀습니다. 비교: diff \"$src\" \"$f\")"
      differs=1; keep=1
    fi
    # hook 과 스크립트는 실행 권한이 있어야 한다. cp 는 권한을 옮기지 않을 수 있다.
    # "그대로 뒀습니다"라고 알린 파일은 권한도 바꾸지 않는다.
    [ "$keep" -eq 1 ] || case "$f" in *.sh | .githooks/*) chmod +x "$f" ;; esac
  done
done
[ "$differs" -eq 0 ] || exit 3
