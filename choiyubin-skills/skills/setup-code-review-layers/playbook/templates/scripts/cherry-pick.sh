#!/bin/sh
# cherry-pick.sh: 출시 브랜치로 넣을 cherry-pick 을 계산하고 확인한다(trunk-based-rules.md 6절, 9절).
#
# 사용법:
#   scripts/cherry-pick.sh pending <대상> rc|live
#       라벨이 붙은 PR 가운데 <대상>에 아직 들어가지 않은 PR 을 merge 한 순서로 출력한다. gh 를 쓴다.
#       한 줄의 형식: "<default branch 의 squash 커밋> #<번호> <제목>". 이 순서대로 cherry-pick 한다.
#   scripts/cherry-pick.sh filter <대상>
#       표준 입력의 "<SHA> <나머지>" 줄 가운데 <대상>에 들어가지 않은 줄만 출력한다. pending 이 쓴다.
#   scripts/cherry-pick.sh verify <base> <head> <default>
#       <base>..<head> 의 커밋이 모두 <default> 의 커밋을 변경 그대로 옮긴 것인지 확인한다. merge-pr.sh 가 쓴다.
#
# <대상>은 브랜치나 태그다.
#   origin/release/1.5   QA 중인 출시 브랜치에 넣을 PR
#   v1.5.0               출시한 빌드에 들어가지 않은 PR. 승인된 빌드는 태그의 커밋이다. 태그 뒤에 브랜치에 넣은 커밋은 빌드에 없다.
# rc   다음 정규 출시. "cp: rc" 와 "cp: live" 를 모두 본다. 브랜치를 자른 뒤에 merge 한 hotfix 는 다음 출시 브랜치에도 없다.
# live 출시한 버전의 hotfix. "cp: live" 만 본다.
#
# 이 스크립트가 있는 이유:
#   라벨은 "출시에 넣을 후보"만 표시한다. cherry-pick 한 뒤에도 지우지 않는다(6절).
#   전에는 cherry-pick PR 을 merge 할 때 사람이 원래 PR 의 라벨을 지웠다. 두 프로젝트에서 아래 문제가 나왔다(2026-12-18).
#     - 지우기를 잊으면, 이미 넣은 PR 이 할 일 목록에 남는다.
#     - 심사 중에 넣은 수정은 라벨이 지워졌는데 출시한 빌드에는 없다. 어느 목록에도 나오지 않는다.
#   그래서 들어갔는지는 사람이 기억하지 않고 git 으로 계산한다.
#   cherry-pick 한 커밋은 SHA 가 새로 생긴다. merge-base 로는 찾지 못한다. 그래서 -x 가 남긴 줄
#   "(cherry picked from commit <SHA>)" 로도 찾는다. 이 줄은 squash merge 뒤에도 남아야 한다.
#   저장소의 squash 기본 메시지가 "Pull request title and commit details" 여야 한다(5절).
#
# 주석의 "N절" 은 setup-code-review-layers 플레이북의 trunk-based-rules.md 기준이다. 프로젝트 문서의 절 번호와 다를 수 있다.
#
# 종료 코드: 0 정상(pending 과 filter 는 출력이 없으면 넣을 PR 이 없다), 1 verify 의 조건을 채우지 못함,
#            2 판정하지 못함(가져오지 않은 커밋, gh 오류), 64 사용법 오류
set -u

# 라벨 이름은 6절에서 고정했다. 바꾸면 6절과 함께 바꾼다.
LABEL_RC='cp: rc'
LABEL_LIVE='cp: live'
# gh pr list 는 최신 PR 부터 이 수만큼 가져온다. 더 있으면 오래된 PR 이 빠진다. 1000 은 검색 API 의 상한이다.
LIMIT=1000

usage() {
  sed -n '3,11p' "$0" | sed 's/^# \{0,1\}//' >&2
  exit 64
}

# default branch 는 origin/HEAD 에서 읽는다. 플레이북 6.4 의 1번(git remote set-head origin -a)이 만든다.
# 전체 이름(refs/remotes/origin/main)을 돌려준다. --short 는 origin/main 이라는 태그나 브랜치가 있으면
# 그쪽을 가리킬 수 있다. 그러면 pending 이 다른 커밋을 기준으로 계산한다. .githooks/pre-push 도 같은 이유로 --short 를 쓰지 않는다.
default_ref() {
  git symbolic-ref -q refs/remotes/origin/HEAD || {
    echo "cherry-pick.sh: origin/HEAD 가 없습니다. 'git remote set-head origin -a' 를 실행하세요." >&2
    return 2
  }
}

# included <SHA> <대상>: 0 들어 있음, 1 들어 있지 않음, 2 판정하지 못함
included() {
  git merge-base --is-ancestor "$1" "$2" 2>/dev/null
  case $? in
    0) return 0 ;;
    1) ;;
    *) return 2 ;;
  esac
  # --fixed-strings: SHA 와 괄호를 정규식으로 읽지 않는다.
  found=$(git log -1 --format=%H --fixed-strings --grep="(cherry picked from commit $1)" "$2") || return 2
  [ -n "$found" ]
}

cmd_filter() {
  target=$1
  git rev-parse -q --verify "$target^{commit}" >/dev/null || {
    echo "cherry-pick.sh: 대상 '$target' 이 없습니다. git fetch origin --tags 를 실행했는지 확인하세요." >&2
    exit 2
  }
  status=0
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    sha=${line%% *}
    # 가져오지 않은 커밋을 "들어 있지 않음"으로 보이면, 이미 넣은 PR 을 다시 넣게 된다.
    if ! git cat-file -e "$sha^{commit}" 2>/dev/null; then
      echo "판정하지 못함: $line (이 저장소에 없는 커밋입니다. git fetch origin 을 실행하세요)" >&2
      status=2
      continue
    fi
    included "$sha" "$target"
    case $? in
      0) ;;
      1) printf '%s\n' "$line" ;;
      *) echo "판정하지 못함: $line" >&2; status=2 ;;
    esac
  done
  exit "$status"
}

cmd_pending() {
  target=$1
  case "$2" in
    rc) labels="$LABEL_RC
$LABEL_LIVE" ;;
    live) labels=$LABEL_LIVE ;;
    *) usage ;;
  esac
  git fetch -q --tags origin || { echo "cherry-pick.sh: origin 을 가져오지 못했습니다." >&2; exit 2; }
  def=$(default_ref) || exit 2
  git rev-parse -q --verify "$target^{commit}" >/dev/null || {
    echo "cherry-pick.sh: 대상 '$target' 이 없습니다." >&2
    exit 2
  }
  # 출시 브랜치를 자른 날보다 먼저 merge 한 PR 은 모두 대상에 들어 있다. 검색을 그날부터로 좁힌다.
  # 라벨을 지우지 않으므로, 좁히지 않으면 지난 출시의 후보가 계속 쌓여서 LIMIT 를 넘는다.
  # 날짜만 비교하므로 자른 날에 merge 한 PR 도 나온다. 그 PR 은 아래 filter 가 거른다.
  # GitHub 검색은 날짜를 UTC 로 읽는다. %cs 는 커밋의 시간대(예: +09:00) 날짜라서, 자른 날 오전(KST)에 merge 한 PR 이 빠졌다.
  cut=$(git merge-base "$target" "$def") || { echo "cherry-pick.sh: '$target' 과 ${def#refs/remotes/} 의 공통 커밋이 없습니다." >&2; exit 2; }
  since=$(TZ=UTC git log -1 --format=%cd --date=format-local:%Y-%m-%d "$cut")
  list=$(printf '%s\n' "$labels" | while IFS= read -r label; do
    out=$(gh pr list --state merged --base "${def#refs/remotes/origin/}" --label "$label" --search "merged:>=$since" --limit "$LIMIT" \
      --json number,title,mergedAt,mergeCommit \
      --jq '.[] | [.mergedAt, .mergeCommit.oid, "#\(.number) \(.title)"] | @tsv') || exit 2
    n=$(printf '%s' "$out" | grep -c . || true)
    [ "$n" -lt "$LIMIT" ] || { echo "cherry-pick.sh: '$label' 의 PR 이 $LIMIT 개입니다. 더 오래된 PR 이 빠졌을 수 있습니다." >&2; exit 2; }
    printf '%s\n' "$out"
  done) || exit 2
  # 두 라벨을 모두 붙인 PR 은 두 번 나온다. merge 한 시각으로 정렬하고 SHA 로 한 번만 남긴다.
  printf '%s\n' "$list" | grep . | sort | awk -F'\t' '!seen[$2]++ { print $2 " " $3 }' | cmd_filter "$target"
}

cmd_verify() {
  base=$1 head=$2 def=$3
  commits=$(git rev-list --reverse "$base..$head") || exit 2
  [ -n "$commits" ] || { echo "cherry-pick 아님: $base 에 없는 커밋이 없습니다."; exit 1; }
  for c in $commits; do
    subject=$(git log -1 --format=%s "$c")
    short=$(git rev-parse --short "$c")
    if [ "$(git rev-list --parents -n 1 "$c" | wc -w)" -gt 2 ]; then
      echo "cherry-pick 아님: $short 는 merge 커밋입니다. $subject"
      exit 1
    fi
    # 줄이 여러 개면 마지막 줄이 이 커밋의 원본이다. cherry-pick 한 커밋을 다시 cherry-pick 하면 줄이 쌓인다.
    orig=$(git log -1 --format=%B "$c" | sed -n 's/^(cherry picked from commit \([0-9a-f]\{40,64\}\))$/\1/p' | tail -n 1)
    if [ -z "$orig" ]; then
      echo "cherry-pick 아님: $short 에 '(cherry picked from commit …)' 줄이 없습니다. $subject"
      exit 1
    fi
    o=$(printf '%s' "$orig" | cut -c1-7)
    if ! git merge-base --is-ancestor "$orig" "$def" 2>/dev/null; then
      echo "cherry-pick 아님: $short 의 원본 $o 이 default branch 에 없습니다. $subject"
      exit 1
    fi
    # 원본이 이미 출시 브랜치에 있으면 같은 변경을 두 번 넣는 것이다. 보통은 한 번 넣은 뒤 되돌린 변경을 다시 넣는 경우다.
    # 되돌린 데는 이유가 있다. 그래서 리뷰를 받게 일반 PR 로 판정한다.
    if git merge-base --is-ancestor "$orig" "$base" 2>/dev/null ||
      [ -n "$(git log -1 --format=%H --fixed-strings --grep="(cherry picked from commit $orig)" "$base")" ]; then
      echo "cherry-pick 아님: $short 의 원본 $o 은 이미 $base 에 들어 있습니다. 다시 넣는 변경은 리뷰를 받습니다. $subject"
      exit 1
    fi
    # default branch 에서 원본을 되돌렸으면 리뷰한 변경이 지금은 맞지 않다는 뜻이다. git revert 가 쓰는 문장으로 찾는다.
    if [ -n "$(git log -1 --format=%H --fixed-strings --grep="This reverts commit $orig" "$orig..$def")" ]; then
      echo "cherry-pick 아님: $short 의 원본 $o 을 default branch 에서 되돌렸습니다. $subject"
      exit 1
    fi
    # 원본의 변경을 이 커밋의 부모 위에 다시 적용한 tree 가 이 커밋의 tree 와 정확히 같은지 본다.
    # git cherry-pick 이 하는 3-way merge 와 같은 계산이다. 공백, 파일 mode, binary 까지 모두 비교한다.
    # 전에는 git patch-id --stable 로 비교했다. patch-id 는 줄 안의 공백을 지우고 해시해서,
    # url = "a b" 와 url = "ab" 나 YAML 들여쓰기만 바꾼 커밋을 같다고 봤다. 그러면 리뷰하지 않은 변경이 이 경로로 들어간다
    # (2026-12-18, 두 프로젝트의 보안 리뷰). 충돌을 푼 커밋은 merge-tree 가 충돌로 끝나서 여기서 막힌다.
    # --merge-base 는 git 2.40 부터 있다. 더 오래된 git 은 실패하고, 그때는 일반 PR 로 판정한다.
    # 충돌이 나도 merge-tree 는 첫 줄에 충돌 표시가 든 tree 를 출력한다. 그래서 종료 코드로 먼저 거른다.
    if replayed=$(git merge-tree --write-tree --merge-base="$orig^" "$c^" "$orig" 2>/dev/null); then
      replayed=$(printf '%s\n' "$replayed" | head -n 1)
    else
      replayed=""
    fi
    if [ -z "$replayed" ] || [ "$replayed" != "$(git rev-parse "$c^{tree}")" ]; then
      echo "변경이 다름: $short 는 원본 $(printf '%s' "$orig" | cut -c1-7) 을 그대로 옮긴 커밋이 아닙니다(충돌을 풀었거나, 고쳤거나, git 2.40 미만). $subject"
      exit 1
    fi
    echo "같음: $short = $(printf '%s' "$orig" | cut -c1-7) $subject"
  done
  exit 0
}

case "${1:-}" in
  pending) [ $# -eq 3 ] || usage; cmd_pending "$2" "$3" ;;
  filter) [ $# -eq 2 ] || usage; cmd_filter "$2" ;;
  verify) [ $# -eq 4 ] || usage; cmd_verify "$2" "$3" "$4" ;;
  *) usage ;;
esac
