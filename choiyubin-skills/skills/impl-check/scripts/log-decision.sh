#!/usr/bin/env bash
# 검사에서 찾은 문제와 고른 방법을 한 행씩 기록한다.
#
# 러너가 혼자 정한 것(오탐 판정, 자동 수정, 리뷰 레벨 등)과 질문 요청에 대한 사용자의 답을 남긴다. 사용자는 검사가 끝난 뒤 이 기록으로 무엇을 찾았고 무엇을 누가 왜 골랐는지 검토한다.
# 그래서 셀은 한 줄이어야 하고(표가 깨지지 않게), 근거는 설명이 아니라 따라가 볼 수 있는 위치(file:line, 명령, 로그 경로)로 쓴다.
#
# 사용: log-decision.sh <파일> <단계> <문제> <선택> <이유> <근거> <결과>
# 열: ts, 단계, 문제, 선택, 이유, 근거, 결과. 파일이 없으면 머리 행을 먼저 쓴다.
# 셀 안의 탭과 줄바꿈은 공백으로 바꾼다. =, +, -, @ 로 시작하는 셀은 스프레드시트가 수식으로 읽지 않게 작은따옴표를 붙인다.
set -uo pipefail

if [ $# -ne 7 ]; then
  echo "사용: log-decision.sh <파일> <단계> <문제> <선택> <이유> <근거> <결과>" >&2
  exit 2
fi

file="$1"
shift
mkdir -p "$(dirname "$file")"
# 머리 행도 >> 로 쓴다. 한 메시지에 묶은 호출이 동시에 첫 행을 쓰면, > 는 먼저 쓴 행을 지운다.
# >> 이면 최악의 경우 머리 행이 한 줄 더 생길 뿐이다(decisions-table.py 는 머리 행을 건너뛴다).
if [ ! -s "$file" ]; then
  printf 'ts\t단계\t문제\t선택\t이유\t근거\t결과\n' >>"$file"
fi

clean() {
  local v="$1"
  v="${v//$'\t'/ }"
  v="${v//$'\r'/ }"
  v="${v//$'\n'/ }"
  case "$v" in
    [=+@-]*) v="'$v" ;;
  esac
  printf '%s' "$v"
}

row="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
for cell in "$@"; do
  row="$row"$'\t'"$(clean "$cell")"
done
printf '%s\n' "$row" >>"$file"
