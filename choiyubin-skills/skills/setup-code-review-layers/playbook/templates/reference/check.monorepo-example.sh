#!/bin/bash
# scripts/check.sh: 이 저장소의 모든 검사를 실행하는 하나의 입구다.
#
# CLAUDE.md, Claude Code hook, CI 가 모두 이 파일을 부른다. 명령을 세 곳에 따로 두면 서로 어긋나기 때문이다.
# 호출하는 쪽은 exit code 를 믿는다. 도구의 실패를 0 으로 바꾸면 모든 계층이 조용히 통과한다.
#
# 사용법: scripts/check.sh <lint|format|format-check|typecheck|test|build|all> [--since <git ref>] [파일...]
# exit: 0 통과, 1 검사 실패, 64 사용법 오류
#
# 패키지와 검사 명령 (각 패키지 폴더에서 실행한다)
#
#   apps/mobile  (설정: pubspec.yaml, analysis_options.yaml)
#     lint          flutter analyze --no-pub                     파일: 뒤에 <.dart 파일>
#     format        dart format .                                파일: dart format <파일>
#     format-check  dart format --output=none --set-exit-if-changed .
#     typecheck     flutter analyze --no-pub --no-fatal-infos
#     test          flutter test --no-pub                        파일: 뒤에 <_test.dart 파일>
#     build         flutter build apk --debug --no-pub
#
#   packages/shared  (설정: pubspec.yaml, analysis_options.yaml)
#     lint          dart analyze --fatal-infos                   파일: 뒤에 <.dart 파일>
#     format        dart format .                                파일: dart format <파일>
#     format-check  dart format --output=none --set-exit-if-changed .
#     typecheck     dart analyze
#     test          dart test                                    파일: 뒤에 <_test.dart 파일>
#     build         없음
#
#   apps/web  (설정: package.json)
#     lint          npm run lint                                 파일: npm run lint -- <src, test 의 .js 파일>
#     format, format-check, typecheck, build  없음
#     test          npm test                                     파일: node --test <테스트 파일>
#
#   packages/util  (설정: package.json)
#     lint, format, format-check, typecheck, build  없음
#     test          npm test                                     파일: node --test <테스트 파일>
#
#   supabase/functions  (설정: deno.json)
#     lint          deno lint                                    파일: deno lint <파일>
#     format        deno fmt                                     파일: deno fmt <파일>
#     format-check  deno fmt --check
#     typecheck     deno check .
#     test          deno task test                               파일: deno test <테스트 파일>
#     build         없음
#
# 의존 관계
#   apps/mobile -> packages/shared  (apps/mobile/pubspec.yaml 의 path 의존성)
#   apps/web    -> packages/util    (apps/web/package.json 의 "@mono/util", 루트 package.json 의 workspaces)
#
# 공유 파일 (바뀌면 --since 가 전체를 검사한다)
#   package.json       npm workspaces 정의
#   package-lock.json  npm workspaces 의 lockfile
#   scripts/check.sh   모든 패키지의 검사 명령
#
# 전제: Flutter 패키지는 --no-pub 으로 실행한다. 검사가 tracked 파일인 apps/mobile/pubspec.lock 을 다시 쓰지 않게 하기 위해서다.
#       새로 clone 했거나 의존성을 바꾸면 apps/mobile 에서 `flutter pub get`, 루트에서 `npm install` 을 먼저 실행한다.
# lint 와 typecheck 의 차이: Dart 의 lint 규칙은 info 로 보고된다. dart analyze 는 info 만 있으면 exit 0 이라서
#       lint 는 info 도 실패로 보고, typecheck 는 error 와 warning 만 실패로 본다.
# build: 저장소에 빌드 대상을 정한 설정이 없다. 서명 설정이 필요 없는 Android debug APK 를 빌드한다.
# 패키지가 아닌 곳: 저장소 루트(검사 설정 없음), supabase/migrations(SQL 검사 설정과 config.toml 없음).
# test-integration 작업은 없다. 로컬 DB, 에뮬레이터, 네트워크가 필요한 테스트가 아직 없기 때문이다.
#
# 패키지를 추가하면 PACKAGES, deps_of, handles_file, run_check 와 이 주석을 함께 고친다.
set -u

PACKAGES="apps/mobile packages/shared apps/web packages/util supabase/functions"
SHARED_FILES="package.json package-lock.json scripts/check.sh"

# deps_of <패키지>: 직접 의존하는 저장소 안의 패키지를 출력한다. 간접 의존은 선택할 때 따라간다.
deps_of() {
  case "$1" in
    apps/mobile) echo packages/shared ;;
    apps/web) echo packages/util ;;
  esac
}

usage() {
  echo "사용법: scripts/check.sh <lint|format|format-check|typecheck|test|build|all> [--since <git ref>] [파일...]" >&2
  exit 64
}

# 호출하는 폴더와 관계없이 같은 결과를 내도록 저장소 루트를 기준으로 삼는다.
unset CDPATH
cd "$(dirname "$0")/.." || exit 1
ROOT=$(pwd -P)

task=${1:-}
case "$task" in
  lint | format | format-check | typecheck | test | build | all) shift ;;
  *) usage ;;
esac

since=""
files=()
while [ $# -gt 0 ]; do
  case "$1" in
    --since)
      [ $# -ge 2 ] || usage
      since=$2
      shift 2
      ;;
    *)
      files+=("$1")
      shift
      ;;
  esac
done

# handles_file <작업> <패키지> <패키지 기준 경로>: 그 패키지의 도구가 이 파일을 검사할 수 있으면 성공한다.
# hook 은 편집한 파일을 가리지 않고 넘긴다. 도구가 모르는 파일로 실패하면 Claude 가 고칠 수 없는 오류를 받는다.
handles_file() {
  case "$2:$1" in
    apps/mobile:lint | apps/mobile:format | packages/shared:lint | packages/shared:format)
      # 생성물과 analyzer 가 제외한 폴더는 전체 검사의 대상이 아니다.
      case "$3" in build/* | .dart_tool/* | android/* | ios/*) return 1 ;; *.dart) return 0 ;; esac
      ;;
    apps/mobile:test | packages/shared:test)
      case "$3" in test/*_test.dart) return 0 ;; esac
      ;;
    apps/web:lint)
      # lint.mjs 는 받은 파일을 확장자와 관계없이 읽는다. 전체 검사의 대상만 넘긴다.
      case "$3" in src/*.js | test/*.js) return 0 ;; esac
      ;;
    # 테스트가 아닌 파일을 node --test 에 주면 테스트 0개로 통과해서 검사한 것처럼 보인다.
    apps/web:test | packages/util:test)
      case "$3" in test/*.js | test/*.mjs | test/*.cjs | *.test.js | *.test.mjs | *.test.cjs) return 0 ;; esac
      ;;
    supabase/functions:format)
      case "$3" in *.ts | *.tsx | *.js | *.jsx | *.mjs | *.mts | *.json | *.jsonc | *.md) return 0 ;; esac
      ;;
    supabase/functions:lint)
      case "$3" in *.ts | *.tsx | *.js | *.jsx | *.mjs | *.mts) return 0 ;; esac
      ;;
    supabase/functions:test)
      case "/$3" in
        *_test.ts | *.test.ts | */test.ts | *_test.tsx | *.test.tsx | *_test.js | *.test.js) return 0 ;;
      esac
      ;;
  esac
  return 1
}

# run_check <작업> <패키지> [절대 경로...]: 패키지 폴더에서 도구를 실행한다. 파일이 없으면 패키지 전체를 검사한다.
# case 에 없는 조합은 그 패키지에 없는 검사다. 건너뛰고 성공으로 본다.
run_check() (
  t=$1
  pkg=$2
  shift 2
  case "$pkg:$t" in
    apps/mobile:* | packages/shared:lint | packages/shared:format | packages/shared:format-check | \
      packages/shared:typecheck | packages/shared:test | apps/web:lint | apps/web:test | packages/util:test | \
      supabase/functions:lint | supabase/functions:format | supabase/functions:format-check | \
      supabase/functions:typecheck | supabase/functions:test) ;;
    *) exit 0 ;;
  esac
  echo "==> [$pkg] $t" >&2
  cd "$ROOT/$pkg" || exit 1
  case "$pkg:$t" in
    apps/mobile:lint) flutter analyze --no-pub "$@" ;;
    apps/mobile:typecheck) flutter analyze --no-pub --no-fatal-infos ;;
    apps/mobile:test) flutter test --no-pub "$@" ;;
    apps/mobile:build) flutter build apk --debug --no-pub ;;
    packages/shared:lint) dart analyze --fatal-infos "$@" ;;
    packages/shared:typecheck) dart analyze ;;
    packages/shared:test) dart test "$@" ;;
    apps/mobile:format | packages/shared:format)
      if [ $# -gt 0 ]; then dart format "$@"; else dart format .; fi
      ;;
    apps/mobile:format-check | packages/shared:format-check) dart format --output=none --set-exit-if-changed . ;;
    apps/web:lint)
      if [ $# -gt 0 ]; then npm run lint -- "$@"; else npm run lint; fi
      ;;
    apps/web:test | packages/util:test)
      if [ $# -gt 0 ]; then node --test "$@"; else npm test; fi
      ;;
    supabase/functions:lint) deno lint "$@" ;;
    supabase/functions:format) deno fmt "$@" ;;
    supabase/functions:format-check) deno fmt --check ;;
    supabase/functions:typecheck) deno check . ;;
    supabase/functions:test)
      if [ $# -gt 0 ]; then deno test "$@"; else deno task test; fi
      ;;
  esac
)

# resolve <파일>: 저장소 안에 있는 파일의 절대 경로를 출력한다. 없는 파일과 저장소 밖의 파일은 실패한다.
# symlink 가 섞인 경로(macOS 의 /tmp 등)도 ROOT 와 비교할 수 있게 pwd -P 로 편다.
resolve() {
  [ -f "$1" ] || return 1
  d=$(cd "$(dirname "$1")" 2>/dev/null && pwd -P) || return 1
  case "$d/" in
    "$ROOT"/*) printf '%s/%s\n' "$d" "$(basename "$1")" ;;
    *) return 1 ;;
  esac
}

# select_since <ref>: 검사할 패키지만 SELECTED 에 남긴다.
# ref 를 풀 수 없거나 git 이 실패하면 좁히지 않는다. 검사를 빼먹는 것보다 더 하는 쪽이 안전하다.
SELECTED=$PACKAGES
select_since() {
  base=$(git rev-parse -q --verify "$1^{commit}" 2>/dev/null) || return 0
  # --no-renames: 파일을 다른 패키지로 옮기면 원래 패키지도 검사해야 한다.
  # core.quotePath=false: 한글 파일 이름이 따옴표로 감싸지면 패키지 경로와 비교할 수 없다.
  tracked=$(git -c core.quotePath=false diff --name-only --no-renames "$base" --) || return 0
  untracked=$(git -c core.quotePath=false ls-files --others --exclude-standard) || return 0
  changed=$'\n'$tracked$'\n'$untracked$'\n'

  for f in $SHARED_FILES; do
    case "$changed" in *$'\n'"$f"$'\n'*) return 0 ;; esac
  done

  SELECTED=""
  for pkg in $PACKAGES; do
    case "$changed" in *$'\n'"$pkg"/*) SELECTED="$SELECTED $pkg" ;; esac
  done

  # 간접 의존까지 따라간다. 더 추가되는 패키지가 없을 때까지 반복한다.
  added=1
  while [ "$added" -eq 1 ]; do
    added=0
    for pkg in $PACKAGES; do
      case " $SELECTED " in *" $pkg "*) continue ;; esac
      for dep in $(deps_of "$pkg"); do
        case " $SELECTED " in
          *" $dep "*)
            SELECTED="$SELECTED $pkg"
            added=1
            break
            ;;
        esac
      done
    done
  done
}

# run_task <작업>: 선택한 패키지를 모두 검사한다.
# 한 패키지가 실패해도 나머지를 실행해서 실패를 한 번에 보여 준다.
# 도구의 exit code 는 1 로 바꾼다. 도구가 64 로 끝나면 호출하는 쪽이 사용법 오류로 읽기 때문이다.
run_task() {
  status=0
  for pkg in $PACKAGES; do
    case " $SELECTED " in *" $pkg "*) ;; *) continue ;; esac
    run_check "$1" "$pkg" || status=1
  done
  return "$status"
}

# run_files <작업>: 받은 파일을 패키지별로 묶어서 그 파일만 검사한다.
# 검사할 파일이 없으면 아무것도 실행하지 않는다. 전체 검사로 넘어가면 README.md 하나에도 모든 패키지가 검사된다.
run_files() {
  status=0
  for pkg in $PACKAGES; do
    matched=()
    for f in "${files[@]}"; do
      abs=$(resolve "$f") || continue
      case "$abs" in
        "$ROOT/$pkg"/*) ;;
        *) continue ;;
      esac
      handles_file "$1" "$pkg" "${abs#"$ROOT/$pkg/"}" && matched+=("$abs")
    done
    [ ${#matched[@]} -gt 0 ] || continue
    run_check "$1" "$pkg" "${matched[@]}" || status=1
  done
  return "$status"
}

# 파일 인자를 받는 작업에 파일이 오면 --since 를 무시한다. 다른 작업은 파일 인자를 쓰지 않는다.
case "$task" in
  lint | format | test)
    if [ ${#files[@]} -gt 0 ]; then
      run_files "$task"
      exit
    fi
    ;;
esac

[ ${#files[@]} -eq 0 ] && [ -n "$since" ] && select_since "$since"

if [ "$task" = all ]; then
  # 처음 실패한 작업에서 멈춘다.
  for t in format-check lint typecheck test build; do
    run_task "$t" || exit 1
  done
else
  run_task "$task"
fi
