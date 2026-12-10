#!/bin/bash
# merge-settings.sh: 템플릿의 .claude/settings.json 을 프로젝트의 .claude/settings.json 에 넣는다 (6.4 의 3번).
#
# 6.4 의 3번: "파일이 이미 있으면 hooks 키와 permissions.deny 의 항목을 합치세요."
# 파일을 덮어쓰면 프로젝트가 이미 쓰는 hook 과 권한 규칙이 없어진다. 그래서 없는 항목만 더한다.
# 프로젝트의 다른 키(env, model 등)와 이미 있는 항목은 건드리지 않는다.
#
# D5-12: "default branch 가 main 이 아니면 규칙의 이름을 바꿉니다."
# 템플릿의 push 규칙 10개 가운데 8개는 main 을 쓴다(나머지 2개는 --no-verify). --default-branch 를 주면 그 이름으로 바꿔서 넣는다.
#
# 사용법 (프로젝트의 저장소 안에서 실행한다):
#   merge-settings.sh [--default-branch <이름>] [--dry-run]
#     --default-branch  생략하면 origin/HEAD 가 가리키는 브랜치를 쓴다. origin/HEAD 가 없으면 원격에 묻는다.
#                       origin 이 없으면 지금 브랜치를 쓴다. 알 수 없으면 exit 65 로 멈춘다.
#     --dry-run         파일을 쓰지 않고 결과를 출력한다.
# 종료 코드: 0 성공, 1 실패(jq 없음, 기존 파일이 JSON 이 아님 등), 64 사용법 오류, 65 default branch 를 알 수 없음
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
TPL="$HERE/../playbook/templates/.claude/settings.json"

BRANCH=""
DRY=0
while [ $# -gt 0 ]; do
  case "$1" in
    --default-branch)
      BRANCH=${2:-}
      [ -n "$BRANCH" ] || { echo "merge-settings.sh: --default-branch 에 이름이 없습니다." >&2; exit 64; }
      shift
      ;;
    --dry-run) DRY=1 ;;
    *)
      sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//' >&2
      exit 64
      ;;
  esac
  shift
done

command -v jq >/dev/null 2>&1 || { echo "merge-settings.sh: jq 가 필요합니다. hook 스크립트도 jq 를 씁니다(플레이북 1.2)." >&2; exit 1; }
ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "merge-settings.sh: git 저장소 안에서 실행하세요." >&2; exit 1; }
cd "$ROOT" || exit 1

# default branch 를 틀리게 정하면 push 를 막는 규칙이 다른 브랜치를 막는다. 틀린 규칙은 조용히 통과한다.
# 그래서 이름을 알 수 없으면 main 으로 가정하지 않고 멈춘다.
if [ -z "$BRANCH" ]; then
  BRANCH=$(git symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##')
  if [ -z "$BRANCH" ] && git remote get-url origin >/dev/null 2>&1; then
    # origin/HEAD 가 없으면(6.4 의 1번을 아직 실행하지 않은 저장소) 원격에 직접 묻는다.
    BRANCH=$(git ls-remote --symref origin HEAD 2>/dev/null | sed -n 's#^ref: refs/heads/\(.*\)[[:space:]]HEAD$#\1#p' | head -1)
    if [ -z "$BRANCH" ]; then
      echo "merge-settings.sh: default branch 를 알 수 없습니다. 'git remote set-head origin -a'(6.4 의 1번)를 먼저 실행하거나 --default-branch <이름>을 주세요." >&2
      exit 65
    fi
  fi
  if [ -z "$BRANCH" ]; then
    # origin 이 없는 저장소: 지금 브랜치를 default branch 로 본다.
    BRANCH=$(git symbolic-ref -q --short HEAD 2>/dev/null)
    [ -n "$BRANCH" ] || { echo "merge-settings.sh: origin 도 없고 지금 브랜치도 없습니다. --default-branch <이름>을 주세요." >&2; exit 65; }
    echo "origin 이 없습니다. 지금 브랜치 '$BRANCH' 를 default branch 로 봅니다." >&2
  fi
fi

DEST=.claude/settings.json
CUR='{}'
if [ -f "$DEST" ]; then
  CUR=$(jq . "$DEST" 2>/dev/null) || { echo "merge-settings.sh: $DEST 를 JSON 으로 읽지 못했습니다. 손으로 합치세요." >&2; exit 1; }
  # 빈 파일(공백만 있는 파일 포함)은 jq 가 아무것도 출력하지 않고 성공한다. 설정이 없는 파일이므로 {} 로 본다.
  [ -n "$CUR" ] || CUR='{}'
fi

# main 을 막는 push 규칙에는 "main" 이 한 번씩 나온다. 그 자리만 바꾼다. --no-verify 규칙에는 "main" 이 없어서 그대로 들어간다.
ADJUST='($tpl[0] | .permissions.deny |= map(if startswith("Bash(git push") then sub("main"; $b) else . end)) as $t'

OUT=$(jq -n --argjson cur "$CUR" --slurpfile tpl "$TPL" --arg b "$BRANCH" "$ADJUST"'
  | $cur
  | .permissions.deny = ((.permissions.deny // []) as $d | $d + [ $t.permissions.deny[] | select(. as $r | $d | index($r) | not) ])
  | .hooks = (reduce ($t.hooks | to_entries[]) as $ev (.hooks // {};
      .[$ev.key] = (reduce $ev.value[] as $group (.[$ev.key] // [];
        (map((.matcher // "") == ($group.matcher // "")) | index(true)) as $i
        | if $i == null then . + [$group]
          else .[$i].hooks = ((.[$i].hooks // []) as $h | $h + [ $group.hooks[] | select(. as $x | $h | map(.command) | index($x.command) | not) ])
          end))))
') || { echo "merge-settings.sh: 합치지 못했습니다." >&2; exit 1; }

if [ "$DRY" -eq 1 ]; then
  printf '%s\n' "$OUT"
else
  # 쓰지 못했는데 아래의 확인이 5/5 와 12/12 를 출력하면 설정된 것으로 잘못 읽는다.
  { mkdir -p .claude && printf '%s\n' "$OUT" >"$DEST"; } || { echo "merge-settings.sh: $DEST 에 쓰지 못했습니다." >&2; exit 1; }
fi

# 6.4 의 3번의 확인 방법: hook 다섯 개와 deny 규칙 열두 개가 파일에 있다.
# hook 은 이벤트, matcher, command 를 묶어서 센다. 템플릿의 두 등록이 같은 command(record-check.sh)를 쓴다.
printf '%s\n' "$OUT" | jq -r --slurpfile tpl "$TPL" --arg b "$BRANCH" 'def triples: [ (.hooks // {}) | to_entries[] | .key as $e | .value[]? | (.matcher // "") as $m | .hooks[]? | [$e, $m, .command] ]; '"$ADJUST"'
  | triples as $have
  | ($t | triples) as $want
  | .permissions.deny as $d
  | "default branch: \($b)",
    "hook: \([ $want[] | select(. as $c | any($have[]; . == $c)) ] | length)/\($want | length)",
    "deny: \([ $t.permissions.deny[] | select(. as $r | $d | index($r)) ] | length)/\($t.permissions.deny | length)"
' >&2
if [ "$(printf '%s\n' "$OUT" | jq -r '.disableAllHooks // false')" = true ]; then
  echo "알림: disableAllHooks 가 true 입니다. hook 이 하나도 실행되지 않습니다. 사용자에게 알리세요." >&2
fi
# D5-12 는 "규칙의 이름을 바꿉니다"라고 쓴다. 이 스크립트는 기존 규칙을 지우지 않는다.
# 그래서 default branch 가 main 이 아닌데 main 을 막는 템플릿 규칙이 남아 있으면 알린다. 지울지는 사용자가 정한다.
if [ "$BRANCH" != main ]; then
  LEFT=$(printf '%s\n' "$OUT" | jq -r --slurpfile tpl "$TPL" '[ $tpl[0].permissions.deny[] | select(startswith("Bash(git push") and contains("main")) ] as $m | [ (.permissions.deny // [])[] | select(. as $r | any($m[]; . == $r)) ] | length')
  [ "$LEFT" = 0 ] || echo "알림: 'main' 을 막는 push 규칙 ${LEFT}개가 파일에 남아 있습니다. default branch 는 '$BRANCH' 입니다. 지울지는 사용자가 정합니다(D5-12)." >&2
fi
# default branch 를 바꾼 저장소(예: develop 에서 main 으로)에는 옛 이름의 규칙 8개가 남는다. 8개가 모두 있는 이름만 알린다.
# 일부만 있으면 프로젝트가 직접 쓴 규칙일 수 있다. main 은 위에서 알린다.
OLD=$(printf '%s\n' "$OUT" | jq -r --slurpfile tpl "$TPL" --arg b "$BRANCH" '
  (.permissions.deny // []) as $d
  | [ $tpl[0].permissions.deny[] | select(startswith("Bash(git push") and contains("main")) ] as $m
  | [ $d[] | capture("^Bash\\(git push \\* (?<n>[^*+: ]+)\\)$") | .n | select(. != $b and . != "main") ] | unique
  | map(select(. as $n | all($m[]; sub("main"; $n) as $r | $d | index($r)))) | join(", ")')
[ -z "$OLD" ] || echo "알림: default branch 가 아닌 '$OLD' 을 막는 push 규칙이 파일에 남아 있습니다. default branch 는 '$BRANCH' 입니다. 지울지는 사용자가 정합니다(D5-12)." >&2
[ "$DRY" -eq 1 ] || echo "쓴 파일: $ROOT/$DEST" >&2
