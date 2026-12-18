#!/bin/sh
# PR 을 merge 해도 되는지 판정한다. 계층 2–5 의 조건을 한 곳에서 본다.
# 주석의 "N절" 은 setup-code-review-layers 플레이북의 trunk-based-rules.md 기준이다. 프로젝트 문서의 절 번호와 다를 수 있다.
#
# 부르는 곳이 둘이다.
#   1. scripts/merge-pr.sh: 사람이 merge 하기 직전에 판정한다.
#   2. .github/workflows/merge-gate.yml: 판정을 merge:ready 나 merge:blocked 라벨로 PR 에 표시한다.
# 판정을 한 파일에 둬서 라벨과 merge 명령이 다른 기준을 쓰지 않게 한다.
#
# GitHub Free 의 비공개 저장소는 조건을 어긴 PR 의 merge 를 막지 못한다. 라벨은 표시다.
# merge 버튼은 merge:blocked 인 PR 에서도 눌린다. 그래서 merge 는 scripts/merge-pr.sh 로만 한다.
#
# 사용법: scripts/merge-gate.sh <PR 번호> [--label] [--no-ai-review | --cherry-pick]
#   --label         판정을 라벨로 붙인다.
#   --no-ai-review  AI 리뷰의 check 와 위험 등급을 보지 않는다. merge-pr.sh 의 --reviewed-by-me 가 쓴다.
#   --cherry-pick   출시 브랜치로 가는 PR 을 cherry-pick PR 로 판정해 달라는 요청이다. 이 스크립트가 직접 확인한다.
#                   base 가 default branch 가 아니고, default branch 의 scripts/cherry-pick.sh verify 가 통과하면
#                   --no-ai-review 에 더해 봇이 연 리뷰 스레드도 보지 않는다. 사람이 연 스레드는 본다. 위험 등급은 "cherry-pick" 으로 출력한다.
#                   그 변경은 원래 PR 에서 리뷰를 받았다. 같은 지적이 다시 열려서 merge 를 막는 것을 피한다(trunk-based-rules.md 13절 5번).
#                   확인하지 못하면 일반 PR 과 같은 조건으로 판정한다. 부른 쪽(merge-pr.sh, Claude)을 믿지 않기 위해서다.
#                   git 저장소 안에서 실행해야 한다. Merge Gate workflow 는 이 옵션을 쓰지 않는다.
# 종료 코드: 0 merge 할 수 있음, 1 막음, 2 판정하지 못함, 3 check 가 아직 끝나지 않음, 64 사용법 오류
# 출력의 마지막 네 줄은 "head: <commit>", "base: <브랜치>", "risk: <등급>", "result: <ready|blocked|pending>" 이다.
# merge-pr.sh 가 줄 맨 앞에서 찾아 읽는다. 판정 과정의 출력은 두 칸 들여써서 이 줄들과 섞이지 않게 한다.
set -u

# "<workflow 이름>/<check 이름>" 을 한 줄에 하나씩 쓴다. check 이름은 job 의 name 이고, name 이 없으면 job 의 키다.
# workflow 파일의 name 과 job 의 이름이 바뀌면 여기도 고친다.
# 계층 2: 필수 CI
REQUIRED_CI='ci/ci-lint
ci/ci-typecheck
ci/ci-test
ci/ci-build'
# 계층 3–5: AI 리뷰, 보안 리뷰, 위험 분류. 설정하지 않은 계층의 줄은 지운다.
# "Code Review/risk" 줄을 지우면 위험 등급을 보지 않는다. 그때 merge-pr.sh 는 medium 과 같은 확인을 받는다.
# 리뷰가 실행되지 않은 PR 이 통과로 보이면 안 된다. 그래서 실패가 아닌 것이 아니라 통과를 요구한다.
REQUIRED_REVIEW='Code Review/risk
Code Review/review
Code Review/threads
Security Review/security-review
Security Review/comments'

usage() {
  echo "사용법: scripts/merge-gate.sh <PR 번호> [--label] [--no-ai-review | --cherry-pick]" >&2
  exit 64
}

pr=""
label=0
ai_review=1
bot_threads=1
cherry_pick=0
for arg in "$@"; do
  case "$arg" in
    --label) label=1 ;;
    --no-ai-review) ai_review=0 ;;
    --cherry-pick) cherry_pick=1 ;;
    -*) usage ;;
    *) [ -z "$pr" ] || usage; pr=$arg ;;
  esac
done
[ -n "$pr" ] || usage
[ "$ai_review" -eq 1 ] || [ "$cherry_pick" -eq 0 ] || usage

tab=$(printf '\t')
repo=${GH_REPO:-$(gh repo view --json nameWithOwner --jq .nameWithOwner)} || exit 2
info=$(gh pr view "$pr" --json state,isDraft,headRefOid,mergeable,baseRefName,labels \
  --jq '[.state, (.isDraft | tostring), .headRefOid, .mergeable, .baseRefName, ([.labels[].name] | join(","))] | @tsv') || exit 2
IFS=$tab read -r state draft head mergeable base labels <<EOF
$info
EOF

echo "PR #$pr (commit $(printf '%s' "$head" | cut -c1-7))"
if [ "$state" != OPEN ]; then
  echo "  열려 있는 PR 이 아닙니다: $state"
  echo "head: $head"
  echo "base: $base"
  echo "risk: none"
  echo "result: blocked"
  exit 1
fi

# cherry-pick PR 인지 확인한다. 판정 기준(cherry-pick.sh)은 default branch 의 파일을 쓴다. PR 이 자기를 판정하는 기준을 고치지 못하게 한다.
# 출력은 두 칸 들여쓴다. merge-pr.sh 는 줄 맨 앞의 "head:", "base:", "risk:", "result:" 만 읽는다.
verify_cherry_pick() {
  def=$(gh repo view "$repo" --json defaultBranchRef --jq .defaultBranchRef.name) || return 1
  if [ "$base" = "$def" ]; then
    echo "  base 가 $def 입니다"
    return 1
  fi
  if ! { git fetch -q origin "refs/heads/$def" 2>/dev/null && def_sha=$(git rev-parse FETCH_HEAD); }; then
    echo "  origin 에서 $def 를 가져오지 못했습니다"
    return 1
  fi
  cp_check=$(mktemp) || return 1
  trap 'rm -f "$cp_check"' EXIT
  if ! git show "$def_sha:scripts/cherry-pick.sh" > "$cp_check" 2>/dev/null; then
    echo "  $def 에 scripts/cherry-pick.sh 가 없습니다"
    return 1
  fi
  # fork 의 PR 도 refs/pull/<번호>/head 로 가져올 수 있다. 판정하는 commit 이 PR 의 head 와 같아야 한다.
  if ! { git fetch -q origin "refs/heads/$base" 2>/dev/null && base_sha=$(git rev-parse FETCH_HEAD) &&
    git fetch -q origin "refs/pull/$pr/head" 2>/dev/null && [ "$(git rev-parse FETCH_HEAD)" = "$head" ]; }; then
    echo "  PR 의 커밋이나 $base 를 가져오지 못했습니다"
    return 1
  fi
  cp_out=$(sh "$cp_check" verify "$base_sha" "$head" "$def_sha" 2>&1)
  cp_status=$?
  [ -z "$cp_out" ] || printf '%s\n' "$cp_out" | sed 's/^/  /'
  return "$cp_status"
}
if [ "$cherry_pick" -eq 1 ]; then
  if verify_cherry_pick; then
    echo "  cherry-pick PR: 모든 커밋이 default branch 의 커밋과 변경이 같습니다. AI 리뷰와 봇의 스레드는 보지 않고, CI 와 사람의 스레드만 봅니다."
    ai_review=0
    bot_threads=0
  else
    echo "  cherry-pick PR 로 확인하지 못했습니다. 일반 PR 과 같은 조건으로 판정합니다."
    cherry_pick=0
  fi
fi

# 등급은 risk job 이 정한다. 그 job 을 요구하지 않는 구성에서는 등급도 요구하지 않는다.
need_tier=0
if [ "$ai_review" -eq 1 ]; then
  case "$REQUIRED_REVIEW" in *"Code Review/risk"*) need_tier=1 ;; esac
fi

# gh pr checks 는 실패한 check 가 있으면 0 이 아닌 코드로 끝난다. 종료 코드는 쓰지 않고 출력을 읽는다.
checks=$(gh pr checks "$pr" --json name,workflow,bucket --jq '.[] | "\(.workflow)/\(.name)\t\(.bucket)"' 2>/dev/null)

# 통과하지 않은 check 를 "이름 = 상태" 로 출력한다. 이름에 공백이 있어서 줄 단위로 읽는다.
not_passed() {
  printf '%s\n' "$1" | while IFS= read -r want; do
    [ -n "$want" ] || continue
    bucket=$(printf '%s\n' "$checks" | awk -F"$tab" -v n="$want" '$1 == n { s = $2 } END { print s }')
    [ "$bucket" = pass ] || echo "$want = ${bucket:-없음}"
  done
}

required=$REQUIRED_CI
if [ "$ai_review" -eq 1 ] && [ -n "$REQUIRED_REVIEW" ]; then
  required="$REQUIRED_CI
$REQUIRED_REVIEW"
fi
problems=$(not_passed "$required")

# 블로그의 규칙: 버그 리뷰와 보안 리뷰의 지적이 열려 있으면 merge 하지 않는다.
# 고치거나, 오탐이면 이유를 답글로 쓰고 스레드를 닫는다. 사람이 단 리뷰 댓글도 같은 규칙을 따른다.
threads=$(gh api graphql --paginate \
  -f owner="${repo%/*}" -f name="${repo#*/}" -F number="$pr" \
  -f query='query($owner: String!, $name: String!, $number: Int!, $endCursor: String) {
    repository(owner: $owner, name: $name) {
      pullRequest(number: $number) {
        reviewThreads(first: 100, after: $endCursor) {
          pageInfo { hasNextPage endCursor }
          nodes { id isResolved comments(first: 1) { nodes { author { __typename } } } }
        }
      }
    }
  }' \
  --jq '.data.repository.pullRequest.reviewThreads.nodes[] | select(.isResolved | not) | "\(.comments.nodes[0].author.__typename // "") \(.id)"') || exit 2
# 스레드를 연 쪽이 GitHub App(AI 리뷰, 보안 리뷰)이면 __typename 이 Bot 이다. 지운 계정은 빈 값이라 사람으로 센다.
if [ "$bot_threads" -eq 0 ]; then
  skipped=$(printf '%s\n' "$threads" | grep -c '^Bot ' || true)
  [ "$skipped" -eq 0 ] || echo "  보지 않음: 봇이 연 리뷰 스레드 $skipped 개 (--cherry-pick)"
  threads=$(printf '%s\n' "$threads" | grep -v '^Bot ' || true)
fi
open_threads=$(printf '%s\n' "$threads" | grep -c . || true)

# 등급은 Code Review workflow 의 risk-label job 이 라벨로 붙인다.
tier=$(printf '%s\n' "$labels" | tr ',' '\n' | sed -n 's/^risk://p')
case "$tier" in low | medium | high) ;; *) tier=none ;; esac
[ "$cherry_pick" -eq 0 ] || tier=cherry-pick

blocked=0
pending=0
if [ "$draft" = true ]; then
  echo "  막음: 초안 PR 입니다"
  blocked=1
fi
# 충돌이 있는 PR 에서는 GitHub 가 pull_request workflow 를 실행하지 않는다. 그러면 check 가 계속 "없음"이라 기다리면 될 것처럼 보인다.
# check 가 통과한 뒤에 충돌이 생긴 PR 은 조건을 모두 채운 것처럼 보인다. 그래서 따로 알린다.
# GitHub 가 아직 계산하지 않았으면 UNKNOWN 이다. 그때는 막지 않는다.
if [ "$mergeable" = CONFLICTING ]; then
  echo "  막음: base 브랜치와 충돌합니다. 충돌을 풀고 push 하세요"
  blocked=1
fi
if [ -n "$problems" ]; then
  printf '%s\n' "$problems" | sed 's/^/  막음: /'
  # 실패한 check 가 없고 실행 중이거나 아직 보이지 않는 check 만 있으면 기다릴 수 있다.
  if printf '%s\n' "$problems" | grep -Eqv ' = (pending|없음)$'; then
    blocked=1
  else
    pending=1
  fi
fi
if [ "$open_threads" -gt 0 ]; then
  echo "  막음: 열린 리뷰 스레드 $open_threads 개"
  # 지적을 고쳐 push 한 직후에는 이전 리뷰의 스레드가 열려 있다. 새 리뷰의 threads job 과 comments job 이 그 스레드를 닫거나, 고치지 않았을 수 있는 중요 지적이면 열어 둔다.
  # 그 job 이 아직 끝나지 않았으면 막지 않고 기다린다(exit 3). 끝난 뒤에도 열려 있으면 막는다.
  if printf '%s\n' "$problems" | grep -Eq '^(Code Review/threads|Security Review/comments) = (pending|없음)$'; then
    pending=1
  else
    blocked=1
  fi
fi
if [ "$need_tier" -eq 1 ] && [ "$tier" = none ]; then
  echo "  막음: 위험 등급 라벨(risk:*)이 없습니다"
  # 분류가 아직 실행 중이면 라벨이 없다. 그때는 위의 check 가 pending 으로 잡는다.
  [ "$pending" -eq 1 ] || blocked=1
fi

# check 와 스레드는 PR 번호로 읽는다. 판정하는 동안 head 나 base 가 바뀌면 그 값은 처음 읽은 commit 의 것이 아닐 수 있다.
# 끝에서 다시 읽고, 바뀌었으면 기다린다(exit 3). 다음 판정은 새 head 와 base 로 하고, merge-pr.sh 는 그 값이 처음 읽은 값과 달라서 멈춘다.
# 바꿨다가 판정이 끝나기 전에 되돌리면 찾지 못한다(알려진 한계). gh pr checks 에는 commit 을 고정하는 옵션이 없다.
now=$(gh pr view "$pr" --json headRefOid,baseRefName --jq '[.headRefOid, .baseRefName] | @tsv') || exit 2
if [ "$now" != "$head$tab$base" ]; then
  echo "  기다림: 판정하는 동안 PR 의 head 나 base 가 바뀌었습니다. 다시 판정합니다"
  pending=1
  blocked=0
fi

if [ "$blocked" -eq 1 ]; then
  result=blocked
elif [ "$pending" -eq 1 ]; then
  result=pending
else
  result=ready
  echo "  조건을 모두 채웠습니다"
fi

# 라벨 이름은 "키:값" 형식이다. 끝나지 않은 check 가 있는 동안에도 merge:blocked 로 둔다.
if [ "$label" -eq 1 ]; then
  if [ "$result" = ready ]; then
    want=merge:ready
    other=merge:blocked
  else
    want=merge:blocked
    other=merge:ready
  fi
  case ",$labels," in
    *",$want,"*) ;;
    *)
      # 라벨이 없으면 GitHub 가 기본 색으로 만든다. 색과 설명을 주려고 먼저 만든다. 이미 있으면 실패하고, 그 실패는 무시한다.
      gh label create merge:ready --repo "$repo" --color 0E8A16 \
        --description "계층 5: merge 조건을 모두 채움. scripts/merge-pr.sh 로 merge" > /dev/null 2>&1 || true
      gh label create merge:blocked --repo "$repo" --color B60205 \
        --description "계층 5: merge 하면 안 됨. check, 열린 스레드, 위험 등급을 확인" > /dev/null 2>&1 || true
      gh api "repos/$repo/issues/$pr/labels" --silent -f "labels[]=$want" || exit 2
      ;;
  esac
  case ",$labels," in
    *",$other,"*) gh api -X DELETE "repos/$repo/issues/$pr/labels/$other" --silent || exit 2 ;;
  esac
  echo "  라벨: $want"
fi

echo "head: $head"
echo "base: $base"
echo "risk: $tier"
echo "result: $result"
case "$result" in
  ready) exit 0 ;;
  pending) exit 3 ;;
  *) exit 1 ;;
esac
