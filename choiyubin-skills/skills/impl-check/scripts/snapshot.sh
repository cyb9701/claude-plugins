#!/usr/bin/env bash
# 작업 트리 스냅샷.
#
# 작업 트리 전체(추적 파일 + 미추적 파일, .gitignore 대상 제외)를 git tree 객체로 기록하고 SHA 를 출력한다.
# 임시 index 파일만 쓰므로 실제 index(스테이징 상태), HEAD, 브랜치, stash, 작업 트리는 바뀌지 않는다.
# 커밋을 만들지 않는다. 미추적 파일의 blob 과 tree 는 참조 없이 .git/objects 에 남고, git gc 가 기본 2주 뒤 지운다.
# 서브모듈은 HEAD 커밋만 기록한다. 서브모듈 안의 미커밋 변경과 assume-unchanged·skip-worktree 파일의 변경은 담기지 않는다.
#
# 사용: snapshot.sh            → 작업 트리 전체의 tree SHA 출력
#       snapshot.sh --staged   → 스테이징된 상태(index)의 tree SHA 출력. 검사 범위가 staged 일 때 범위의 끝으로 쓴다.
# 비교: git diff --stat <SHA_A> <SHA_B>
set -euo pipefail

# 인자는 하나까지다. 뒤에 붙은 인자를 조용히 버리면 호출한 쪽이 다른 모드로 찍힌 줄 모른다.
[ "$#" -le 1 ] || { echo "사용: snapshot.sh [--staged]" >&2; exit 2; }
mode="${1:-}"
case "$mode" in
  "" | --staged) ;;
  *)
    echo "사용: snapshot.sh [--staged]" >&2
    exit 2
    ;;
esac

# 종료 코드가 아니라 출력을 본다. .git 안에서는 false 를 출력하고 0 으로 끝난다.
[ "$(git rev-parse --is-inside-work-tree 2>/dev/null)" = true ] || {
  echo "snapshot.sh: git 작업 트리 안에서 실행한다." >&2
  exit 1
}

tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
tmp_index="$tmp_dir/index"

# 실제 index 를 복사해 시작점으로 쓴다. 추적 파일은 바뀐 것만 다시 해시하므로 빠르다.
# 미추적 파일은 실제 index 에 없으므로 매번 해시한다(실측: 200MB 파일 1개에 약 1초).
# -p 로 index 파일의 mtime 을 보존한다. git 은 index 파일과 같은 초에 바뀐 항목을 다시 해시해(racy git) 같은 크기의 수정을 잡는다.
# 복사본의 mtime 이 현재 시각이 되면 이 검사가 꺼진다. 그러면 같은 초에 스테이징한 뒤 다시 고친 파일을 옛 내용으로 기록한다(실측 5/5).
# --staged 도 복사본에서 write-tree 한다. write-tree 는 실제 index 파일을 다시 쓸 수 있기 때문이다(cache-tree 갱신).
real_index="$(git rev-parse --git-path index)"
if [ -f "$real_index" ]; then
  cp -p "$real_index" "$tmp_index"
fi

cd "$(git rev-parse --show-toplevel)"
# 임시 index 에 쓰는 명령에만 붙인다.
# - core.splitIndex=false: split index 저장소에서 sharedindex 파일을 .git 에 새로 만들지 않는다.
#   만들면 만료 정리(splitIndex.sharedIndexExpire)가 실제 index 가 가리키는 sharedindex 를 지울 수 있다(실측: expire=now 에서 실제 index 가 깨졌다).
# - core.hooksPath=/dev/null: index 를 쓸 때 도는 post-index-change 훅을 부르지 않는다. 임시 index 는 사용자의 index 가 아니다.
tmpgit() { GIT_INDEX_FILE="$tmp_index" git -c core.splitIndex=false -c core.hooksPath=/dev/null "$@"; }
if [ "$mode" != "--staged" ]; then
  # --ignore-errors 는 경로 단위 오류(커밋 없는 내장 저장소, 읽기 권한 없는 파일)만 건너뛰고 종료 코드 1을 낸다.
  # clean filter 실패 같은 fatal 은 128 로 끝나고 임시 index 를 쓰지 않는다. 그대로 write-tree 하면 스테이징 상태만 담긴
  # tree 가 나와 미스테이징·미추적 변경 전체가 빠진다(실측). 그래서 128 이면 SHA 없이 실패한다.
  rc=0
  tmpgit add -A --ignore-errors || rc=$?
  if [ "$rc" -ge 128 ]; then
    echo "snapshot.sh: git add 가 중단됐다(종료 코드 $rc). 스냅샷을 만들지 않는다. 위 fatal 줄을 보고한다." >&2
    exit 1
  elif [ "$rc" -ne 0 ]; then
    echo "snapshot.sh: 경고: 위 오류의 경로는 스냅샷에서 빠졌다. 최종 보고에 적는다." >&2
  fi
fi
tmpgit write-tree
