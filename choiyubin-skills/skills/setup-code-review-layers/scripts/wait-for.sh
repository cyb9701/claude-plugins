#!/bin/bash
# wait-for.sh: 사람이 터미널에서 하는 일이 끝날 때까지 기다린다.
#
# 사람만 하는 일(default branch push, secret 넣기, merge-pr.sh)이 끝나면 사용자가 "끝났다"고 다시 입력해야 했다.
# 이 스크립트가 GitHub 의 상태로 끝을 확인해서 그 입력을 없앤다. 아무것도 바꾸지 않는다.
#
# 사용법 (끝나면 exit 0, 시간이 지나면 exit 124):
#   wait-for.sh push <브랜치> [초]                    원격의 <브랜치> 가 로컬 <브랜치> 와 같아질 때까지
#   wait-for.sh secret <소유자>/<저장소> [초] [--since <YYYY-MM-DDTHH:MM:SSZ>]
#                                                     secret CLAUDE_CODE_OAUTH_TOKEN 이 있을 때까지.
#                                                     --since 를 주면 그 시각 뒤에 바뀐 경우만 끝으로 본다.
#   wait-for.sh merge <소유자>/<저장소> <PR 번호> [초]  PR 이 merge 될 때까지. 닫히기만 하면 exit 3.
# [초] 의 기본값은 540 이다. Claude Code 의 도구 호출 한 번(최대 10분) 안에 끝나게 잡았다.
set -u
MODE=${1:-}
[ $# -gt 0 ] && shift
INTERVAL=${WAIT_FOR_INTERVAL:-10}

case "$MODE" in
  push)
    B=${1:?브랜치}; LIMIT=${2:-540}
    LOCAL=$(git rev-parse --verify -q "$B") || { echo "로컬 브랜치 $B 가 없습니다." >&2; exit 64; }
    echo "원격 $B 가 $(printf '%.7s' "$LOCAL") 이 되기를 기다립니다(최대 ${LIMIT}초)."
    END=$(( $(date +%s) + LIMIT ))
    while [ "$(date +%s)" -lt "$END" ]; do
      git fetch -q origin "$B" 2>/dev/null
      if [ "$(git rev-parse -q --verify "origin/$B")" = "$LOCAL" ]; then echo "push 를 확인했습니다."; exit 0; fi
      sleep "$INTERVAL"
    done
    ;;
  secret)
    R=${1:?소유자/저장소}; shift
    LIMIT=540; SINCE=""
    while [ $# -gt 0 ]; do
      case "$1" in
        --since)
          # 값이 없으면 shift 2 가 실패해서 반복이 끝나지 않는다. 형식이 다르면 문자열 비교가 시간 비교가 되지 않는다.
          case "${2:-}" in
            [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z) SINCE=$2; shift 2 ;;
            *) echo "wait-for.sh: --since 에는 UTC 시각을 YYYY-MM-DDTHH:MM:SSZ 형식으로 주세요. 예: \$(date -u +%Y-%m-%dT%H:%M:%SZ)" >&2; exit 64 ;;
          esac
          ;;
        *) LIMIT=$1; shift ;;
      esac
    done
    echo "$R 의 secret CLAUDE_CODE_OAUTH_TOKEN 을 기다립니다(최대 ${LIMIT}초)."
    END=$(( $(date +%s) + LIMIT ))
    while [ "$(date +%s)" -lt "$END" ]; do
      U=$(gh api "repos/$R/actions/secrets/CLAUDE_CODE_OAUTH_TOKEN" --jq .updated_at 2>/dev/null || true)
      # ISO 8601 UTC 문자열은 사전 순서가 시간 순서와 같다.
      if [ -n "$U" ] && { [ -z "$SINCE" ] || [[ "$U" > "$SINCE" ]] || [ "$U" = "$SINCE" ]; }; then
        echo "secret 을 확인했습니다(updated_at $U). 값은 읽을 수 없습니다. 리뷰의 첫 실행으로 확인합니다."
        exit 0
      fi
      sleep "$INTERVAL"
    done
    ;;
  merge)
    R=${1:?소유자/저장소}; N=${2:?PR 번호}; LIMIT=${3:-540}
    echo "$R 의 PR #$N 이 merge 되기를 기다립니다(최대 ${LIMIT}초)."
    END=$(( $(date +%s) + LIMIT ))
    while [ "$(date +%s)" -lt "$END" ]; do
      ST=$(gh pr view "$N" --repo "$R" --json state --jq .state 2>/dev/null || true)
      case "$ST" in
        MERGED) echo "merge 를 확인했습니다."; exit 0 ;;
        CLOSED) echo "PR #$N 이 merge 되지 않고 닫혔습니다." >&2; exit 3 ;;
      esac
      sleep "$INTERVAL"
    done
    ;;
  *) awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print } /^set -u/ { exit }' "$0"; exit 64 ;;
esac
echo "시간이 지났습니다. 사용자가 끝냈다고 알리면 다시 실행하세요." >&2
exit 124
