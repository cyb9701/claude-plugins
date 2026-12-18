#!/bin/sh
# 사람이 PR 을 merge 하는 명령이다. 계층 5 의 승인은 이 명령을 실행하는 것이다.
# 주석의 "N절" 은 setup-code-review-layers 플레이북의 trunk-based-rules.md 기준이다. 프로젝트 문서의 절 번호와 다를 수 있다.
#
# GitHub Free 의 비공개 저장소에서는 ruleset 과 branch protection 을 쓸 수 없다.
# GitHub 는 check 가 실패했거나 리뷰 지적이 열려 있는 PR 의 merge 를 막지 않는다. 그래서 merge 를 이 명령으로만 한다.
# GitHub 는 작성자가 자기 PR 을 승인하는 것도 허용하지 않는다. 혼자 개발할 때는 이 명령의 실행이 승인을 대신한다.
#
# 순서:
#   1. scripts/merge-gate.sh 로 조건을 판정한다. 조건을 채우지 못하면 merge 하지 않는다.
#   2. 위험 등급에 맞는 확인을 받는다.
#        low     확인 없이 merge 한다. 자동 검사가 통과했다.
#        medium  사람이 PR 본문과 리뷰 지적을 읽었는지 묻는다.
#        high    사람이 diff 전체를 읽었는지 묻는다. 확인 문구를 입력해야 한다.
#   3. 판정한 commit 만 merge 한다.
#
# 사용법: scripts/merge-pr.sh <PR 번호> [--reviewed-by-me "<이유>"] [gh pr merge 옵션...]
#   옵션이 없으면 --squash --delete-branch 로 merge 한다.
#   --reviewed-by-me  AI 리뷰를 받을 수 없는 PR 을 사람의 리뷰로 merge 한다. 예: workflow 파일을 고친 PR.
#                     CI 와 열린 스레드는 그대로 본다. 등급은 high 로 다룬다. 이유를 PR 에 댓글로 남긴다.
#
# 출시 브랜치로 가는 cherry-pick PR (trunk-based-rules.md 13절 5번):
#   base 가 default branch 가 아니면 merge-gate.sh 에 --cherry-pick 을 준다. merge-gate.sh 가 scripts/cherry-pick.sh verify 로 PR 의 커밋을 확인한다.
#   모든 커밋이 default branch 의 커밋을 변경 그대로 옮긴 것이면 AI 리뷰의 check, 위험 등급, 봇이 연 스레드를 보지 않는다.
#   그 변경은 원래 PR 에서 리뷰를 받았다. 다시 받은 리뷰는 같은 지적을 열어서 merge 를 막았다(2026-12-18, 실제 프로젝트).
#   CI 와 사람이 연 스레드는 그대로 본다. 출시 브랜치 위에서 빌드와 테스트가 통과하는지는 원래 PR 이 확인하지 않았다.
#   충돌을 풀었거나 고친 커밋이 있으면 일반 PR 과 같은 조건으로 판정한다.
set -u

# check 가 끝나기를 기다리는 시간(초). 리뷰는 보통 몇 분 안에 끝난다.
WAIT_SECONDS=${MERGE_PR_WAIT_SECONDS:-1200}
# check 가 아직 보이지 않을 때 기다리는 시간(초). PR 을 연 직후와 job 이 다음 job 으로 넘어가는 사이에는 check 가 없다.
MISSING_GRACE=90

usage() {
  echo '사용법: scripts/merge-pr.sh <PR 번호> [--reviewed-by-me "<이유>"] [gh pr merge 옵션...]' >&2
  exit 64
}

pr=${1:-}
[ -n "$pr" ] || usage
shift
reason=""
# --reviewed-by-me 는 gh pr merge 옵션의 앞이나 뒤 어디에 와도 받는다.
# 받지 못하면 gh pr merge 에 그대로 넘어가서, 등급 확인을 마친 뒤에 merge 가 실패한다.
# sh 에는 배열이 없다. 인자를 하나씩 보고, 남길 인자는 목록의 끝으로 옮긴다. 한 바퀴 돌면 남길 인자만 원래 순서로 남는다.
n=$#
while [ "$n" -gt 0 ]; do
  case "$1" in
    --reviewed-by-me)
      [ "$n" -ge 2 ] && [ -n "${2:-}" ] || usage
      reason=$2
      shift 2
      n=$((n - 2))
      ;;
    *)
      set -- "$@" "$1"
      shift
      n=$((n - 1))
      ;;
  esac
done
[ "$#" -gt 0 ] || set -- --squash --delete-branch

# 블로그의 규칙: 에이전트의 승인은 사람의 승인으로 세지 않는다.
# 에이전트가 실행하는 명령에는 터미널이 없다. 사람이 터미널에서 실행할 때만 진행한다.
if [ ! -t 0 ]; then
  echo "merge 하지 않음: 이 명령은 사람이 터미널에서 직접 실행합니다." >&2
  exit 1
fi

# 판정 기준은 default branch 의 merge-gate.sh 다. merge-gate.yml 과 같다.
# 이 명령은 보통 작업 브랜치가 checkout 된 폴더에서 실행한다. 그 폴더의 파일을 쓰면 PR 이 자기를 판정하는 기준을 고칠 수 있다.
# default branch 에 파일이 없을 때(설정 PR)는 --reviewed-by-me 로만 지금 폴더의 파일을 쓴다. 사람이 diff 전체를 읽는 경로이기 때문이다.
gate=$(mktemp) || exit 1
trap 'rm -f "$gate"' EXIT
trap 'exit 130' INT TERM
def=$(gh repo view --json defaultBranchRef --jq .defaultBranchRef.name) || exit 1
# refs/heads 로 쓴다. 원격에 이름이 같은 태그가 있으면 짧은 이름은 태그를 가져온다.
git fetch -q origin "refs/heads/$def" || { echo "merge 하지 않음: origin 에서 $def 를 가져오지 못했습니다." >&2; exit 1; }
def_sha=$(git rev-parse FETCH_HEAD) || exit 1
if ! git show "$def_sha:scripts/merge-gate.sh" > "$gate" 2>/dev/null; then
  if [ -z "$reason" ]; then
    echo "merge 하지 않음: $def 브랜치에 scripts/merge-gate.sh 가 없습니다. 이 파일을 처음 넣는 PR 이면 --reviewed-by-me 를 쓰세요." >&2
    exit 1
  fi
  cp "$(dirname "$0")/merge-gate.sh" "$gate" || exit 1
fi

# 판정한 commit 과 merge 하는 commit 이 같아야 한다. 기다리는 동안 새 commit 이 오면 merge 를 거부하게 한다.
pr_refs=$(gh pr view "$pr" --json headRefOid,baseRefName --jq '"\(.headRefOid) \(.baseRefName)"') || exit 1
head=${pr_refs%% *}
base=${pr_refs#* }

# 출시 브랜치로 가는 PR 은 cherry-pick PR 인지 merge-gate.sh 가 확인한다. 확인하지 못하면 일반 PR 과 같은 조건으로 판정한다.
# 1.7.3 까지의 merge-gate.sh 는 --cherry-pick 을 확인 없이 믿었다. default branch 에 그 파일이 남아 있으면 옵션을 주지 않는다.
cherry_pick=0
if [ -z "$reason" ] && [ "$base" != "$def" ] && grep -q '^verify_cherry_pick()' "$gate"; then
  cherry_pick=1
  echo "base 가 $base 입니다. cherry-pick PR 인지 확인합니다."
fi

# --reviewed-by-me 는 정해진 조건 밖의 merge 다. 그 판정을 라벨로 붙이지 않는다.
run_gate() {
  if [ -n "$reason" ]; then
    sh "$gate" "$pr" --no-ai-review
  elif [ "$cherry_pick" -eq 1 ]; then
    sh "$gate" "$pr" --cherry-pick "$@"
  else
    sh "$gate" "$pr" "$@"
  fi
}

# check 가 끝날 때까지 기다린다. 실패한 check 가 있으면 바로 멈춘다.
waited=0
missing_since=""
while :; do
  out=$(run_gate)
  status=$?
  [ "$status" -eq 3 ] || break
  # 실행 중인 check 가 하나도 없고 보이지 않는 check 만 있으면, 그 check 는 오지 않을 수 있다.
  if printf '%s\n' "$out" | grep -q ' = pending$'; then
    missing_since=""
  else
    [ -n "$missing_since" ] || missing_since=$waited
    [ $((waited - missing_since)) -lt "$MISSING_GRACE" ] || break
  fi
  [ "$waited" -lt "$WAIT_SECONDS" ] || break
  [ "$waited" -gt 0 ] || echo "check 가 끝나기를 기다립니다."
  sleep 10
  waited=$((waited + 10))
done

# 마지막 판정을 라벨로도 붙인다. 손으로 스레드를 닫은 뒤에는 라벨이 낡아 있을 수 있다.
out=$(run_gate --label)
status=$?
printf '%s\n' "$out"
if [ "$status" -ne 0 ]; then
  echo "merge 하지 않음." >&2
  exit 1
fi

# 줄 맨 앞에서만 찾는다. 판정 과정의 출력은 두 칸 들여쓴다.
tier=$(printf '%s\n' "$out" | sed -n 's/^risk: //p')
# 판정한 base 가 처음 읽은 base 와 같아야 한다. 기다리는 동안 base 를 바꿨다가 되돌리면 다른 base 로 판정한 결과로 merge 하게 된다.
# 1.7.6 까지의 merge-gate.sh 는 이 줄을 출력하지 않는다. 그때는 아래의 마지막 확인만 한다.
gate_base=$(printf '%s\n' "$out" | sed -n 's/^base: //p')
if [ -n "$gate_base" ] && [ "$gate_base" != "$base" ]; then
  echo "merge 하지 않음: 판정한 base($gate_base)가 처음 읽은 base($base)와 다릅니다. 다시 실행하세요." >&2
  exit 1
fi
# head 도 같다. 기다리는 동안 force-push 로 바꿨다가 되돌리면, 마지막 판정은 다른 commit 을 본 것이다.
# --match-head-commit 은 merge 하는 순간의 head 만 확인한다. 1.7.8 까지의 merge-gate.sh 는 이 줄을 출력하지 않는다.
gate_head=$(printf '%s\n' "$out" | sed -n 's/^head: //p')
if [ -n "$gate_head" ] && [ "$gate_head" != "$head" ]; then
  echo "merge 하지 않음: 판정한 commit($(printf '%s' "$gate_head" | cut -c1-7))이 처음 읽은 commit($(printf '%s' "$head" | cut -c1-7))과 다릅니다. 다시 실행하세요." >&2
  exit 1
fi
# AI 리뷰를 받지 않은 변경은 가장 엄격하게 다룬다.
[ -z "$reason" ] || tier=high

gh pr view "$pr" --json title,url --jq '"\(.title)\n\(.url)"'
case "$tier" in
  low)
    echo "등급 low: 확인 없이 merge 합니다."
    ;;
  medium)
    echo "등급 medium: PR 본문(의도, 설계, 영향, 테스트, 위험, 되돌리는 방법)과 리뷰 지적을 읽었습니까?"
    printf 'merge 하려면 y 를 입력하세요: '
    read -r answer
    [ "$answer" = y ] || { echo "merge 하지 않음." >&2; exit 1; }
    ;;
  high)
    echo "등급 high: diff 전체를 읽었습니까? 두 번째 사람이 없으므로 직접 읽어야 합니다."
    # 번호에 따라 조사가 달라지지 않게 문구를 문장 끝에 둔다.
    printf 'merge 하려면 이 문구를 입력하세요. merge %s: ' "$pr"
    read -r answer
    [ "$answer" = "merge $pr" ] || { echo "merge 하지 않음." >&2; exit 1; }
    ;;
  cherry-pick)
    echo "cherry-pick: $base 에 넣습니다. 원래 PR 에서 리뷰한 변경과 같습니다. 이 수정을 이번 출시에 넣는 것이 맞습니까?"
    printf 'merge 하려면 y 를 입력하세요: '
    read -r answer
    [ "$answer" = y ] || { echo "merge 하지 않음." >&2; exit 1; }
    ;;
  *)
    # 위험 분류를 설정하지 않은 저장소다. 등급이 없으므로 사람이 읽었는지를 항상 묻는다.
    echo "등급 없음: PR 본문과 변경을 읽었습니까?"
    printf 'merge 하려면 y 를 입력하세요: '
    read -r answer
    [ "$answer" = y ] || { echo "merge 하지 않음." >&2; exit 1; }
    ;;
esac

# 조건 밖의 merge 는 기록을 남긴다. 나중에 왜 AI 리뷰 없이 merge 했는지 알 수 있어야 한다.
# 댓글은 아래의 base 확인과 gh pr merge 보다 앞에 단다. 댓글을 다는 시간만큼 base 확인과 merge 사이의 틈이 벌어지지 않게 한다.
# 그래서 merge 가 멈춰도 댓글은 남는다. 문구를 "시도합니다"로 쓰는 이유다. merge 했는지는 PR 의 상태로 확인한다.
if [ -n "$reason" ]; then
  gh pr comment "$pr" --body "<!-- merge-override -->
AI 리뷰 없이 사람의 리뷰로 merge 를 시도합니다. commit $(printf '%s' "$head" | cut -c1-7).

이유: $reason" > /dev/null || exit 1
fi

# 판정은 base 에 따라 다르다(cherry-pick PR 은 AI 리뷰를 보지 않는다). --match-head-commit 은 head 만 확인한다.
# 확인을 받는 동안 base 가 바뀌었으면 merge 하지 않는다. 예: 출시 브랜치로 판정한 PR 의 base 를 default branch 로 바꿈.
# 다시 읽은 뒤 gh pr merge 까지의 틈은 남는다. 그래서 이 확인을 merge 바로 앞에 둔다. gh pr merge 에는 base 를 고정하는 옵션이 없다.
now_base=$(gh pr view "$pr" --json baseRefName --jq .baseRefName) || {
  echo "merge 하지 않음: PR 의 base 를 다시 읽지 못했습니다. 다시 실행하세요." >&2
  exit 1
}
if [ "$now_base" != "$base" ]; then
  echo "merge 하지 않음: 판정하는 동안 PR 의 base 가 $base 에서 $now_base 로 바뀌었습니다. 다시 실행하세요." >&2
  exit 1
fi

gh pr merge "$pr" --match-head-commit "$head" "$@"
