#!/bin/bash
# section.sh: 플레이북에서 절 하나만 출력한다.
#
# 플레이북은 2,700줄이 넘는다. 전체를 읽으면 컨텍스트를 크게 쓴다.
# 그래서 설정 단계마다 그 단계의 절만 읽는다. 절은 줄 번호가 아니라 제목으로 찾는다.
# 플레이북을 고쳐서 줄 번호가 달라져도 이 스크립트와 SKILL.md 를 고치지 않기 위해서다.
#
# 사용법:
#   section.sh --toc              제목과 줄 번호의 목록
#   section.sh <절>               그 절을 출력한다. 예: 1.1, 6.4, "부록 A", "결정 기록"
#   section.sh <절> --all         "## N." 절을 하위 절(N.1, N.2 ...)까지 모두 출력한다.
#                                 --all 이 없으면 "## N." 절은 첫 하위 절 앞까지만 출력하고 하위 절의 제목을 나열한다.
#                                 문서의 앞부분(전제, 범위)은 section.sh "코드 리뷰 계층 설정 플레이북" 으로 읽는다.
#   section.sh --records <절>     테스트 기록(playbook-test-records.md)에서 찾는다. 하위 제목까지 모두 출력한다.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
FILE="$HERE/../playbook/code-review-layer-playbook.md"
ALL=0
TOC=0
KEY=""

usage() {
  sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//' >&2
  exit 64
}

while [ $# -gt 0 ]; do
  case "$1" in
    --toc) TOC=1 ;;
    --all) ALL=1 ;;
    --records)
      FILE="$HERE/../playbook/playbook-test-records.md"
      # 테스트 기록의 본문은 번호 없는 하위 제목 아래에 있다. 절 번호로 따로 읽을 수 없어서 절 전체를 출력한다.
      ALL=1
      ;;
    -h | --help) usage ;;
    -*) usage ;;
    *) KEY=$1 ;;
  esac
  shift
done

[ -f "$FILE" ] || { echo "section.sh: 파일이 없습니다: $FILE" >&2; exit 1; }

# 코드 블록 안의 "## 처음 설정" 같은 줄은 제목이 아니다. fence 안에서는 제목을 찾지 않는다.
if [ "$TOC" -eq 1 ]; then
  awk '/^ *```/ { fence = !fence; next } !fence && /^##?#?#? / { printf "%5d  %s\n", NR, $0 }' "$FILE"
  exit 0
fi

[ -n "$KEY" ] || usage

awk -v key="$KEY" -v all="$ALL" '
function level(s,   n) { n = 0; while (substr(s, n + 1, 1) == "#") n++; return n }
# "1" 이 "1.1 ..." 에 맞지 않게 한다. 키 뒤에는 공백, 쌍점, "마침표와 공백"만 올 수 있다.
function matches(t, k,   r) {
  if (t == k) return 1
  if (index(t, k) != 1) return 0
  r = substr(t, length(k) + 1)
  return (r ~ /^[ :]/ || r ~ /^\. /)
}
/^ *```/ { fence = !fence }
{
  heading = (!fence && $0 ~ /^##?#?#? /)
  if (heading) {
    lv = level($0)
    title = substr($0, lv + 2)
    if (state == 1 && lv <= stop) {
      if (top <= 2 && lv == top + 1 && !all) { state = 2 } else { exit }
    }
    if (state == 2) {
      if (lv <= top) exit
      if (lv == top + 1) subs[++n] = title
    }
    if (state == 0 && matches(title, key)) {
      state = 1; found = 1; top = lv
      stop = (lv <= 2 && !all) ? lv + 1 : lv
      print; next
    }
  }
  if (state == 1) print
}
END {
  if (!found) { print "section.sh: \"" key "\" 절이 없습니다. --toc 로 제목을 확인하세요." > "/dev/stderr"; exit 1 }
  if (n > 0) {
    print "---"
    print "(하위 절은 출력하지 않았습니다. 절 번호로 따로 읽으세요.)"
    for (i = 1; i <= n; i++) print "- " subs[i]
  }
}' "$FILE"
