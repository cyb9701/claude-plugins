#!/usr/bin/env bash
# 끝난 검사의 기록 디렉터리를 검사 대상 저장소의 git 공통 디렉터리 아래로 복사해 남긴다.
#
# 기록 디렉터리는 scratchpad 에 있다. 실행 중에 권한을 묻지 않고 쓸 수 있는 곳이지만, 세션이 끝나거나 재부팅·정리로 지워진다
# (실측: 11/10~11/16 실행 7회 중 5회의 scratchpad 가 사라졌다). 사용자는 검사가 끝난 뒤 보고와 기록으로 결정을 검토하므로,
# 끝날 때 한 번 저장소 곁에 복사한다.
# 위치가 <git 공통 디렉터리>/impl-check 인 이유:
# - 작업 트리 안에 두면 미추적 파일이 되어 다음 검사의 스냅샷과 범위에 섞인다. .git 안은 git add -A 가 보지 않는다.
# - worktree 는 공통 디렉터리를 같이 쓰므로 worktree 를 지워도 기록이 남는다. 저장소 본체를 지우면 함께 사라진다.
# 자동으로 지우지 않는다. 한 번에 0.5~3MB 다(실측). 지울지는 사용자가 정한다.
#
# 사용: archive-run.sh <기록 디렉터리>    (검사 대상 저장소 안에서 실행한다)
# 출력: archived=<보존 디렉터리 절대 경로>
# 종료 코드: 0 = 성공, 1 = 실패, 2 = 사용법 오류
set -euo pipefail

[ "$#" -eq 1 ] || { echo "사용: archive-run.sh <기록 디렉터리>" >&2; exit 2; }
src="${1%/}"
[ -d "$src" ] || { echo "archive-run.sh: 기록 디렉터리가 없다: $src" >&2; exit 1; }
common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || {
  echo "archive-run.sh: 검사 대상 저장소 안에서 실행한다(cd \"<저장소 루트>\" &&)." >&2
  exit 2
}

branch="$(git branch --show-current 2>/dev/null || true)"
branch="${branch:-detached}"
# 같은 분(MMDD-HHmm)에 다른 worktree 에서 돈 검사와 이름이 겹치지 않게 브랜치 이름을 붙인다.
name="$(basename "$src")-${branch//\//-}"
dest="$common/impl-check/$name"
# 앞 기록을 덮어쓰지 않는다. 같은 이름이 있으면 번호를 붙인다.
n=2
while [ -e "$dest" ]; do
  dest="$common/impl-check/$name-$n"
  n=$((n + 1))
done
mkdir -p "$common/impl-check"
cp -R "$src" "$dest"
echo "archived=$dest"
