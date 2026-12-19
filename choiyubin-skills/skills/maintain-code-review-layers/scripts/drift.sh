#!/bin/bash
# drift.sh: setup-code-review-layers 가 프로젝트를 읽고 쓴 파일이 지금 프로젝트와 맞는지, 그 신호를 모은다.
# 아무것도 바꾸지 않는다. 판정(맞음, 낡음)은 하지 않는다. 판정은 SKILL.md 의 기준으로 Claude 가 한다.
#
# 이 스크립트가 있는 이유:
#   setup 은 그때의 프로젝트를 읽고 scripts/check.sh, verify skill, REVIEW.md 의 경로, .github/risk-paths,
#   setup action 을 썼다. 그 뒤에 패키지, 실행 방법, 폴더, 도구 버전이 바뀌면 이 파일들은 말없이 낡는다.
#   낡은 check.sh 는 새 패키지를 검사하지 않고, 낡은 risk-paths 는 새 결제 폴더를 low 로 둔다. 오류가 나지 않는다.
#   그래서 "마지막으로 맞춘 뒤에 무엇이 바뀌었는가"를 git 이력과 로그에서 기계적으로 모은다.
#
# 기준 시점:
#   대상 파일마다 그 파일을 마지막으로 바꾼 commit 이다(origin/<default branch> 기준). 상태 파일을 두지 않는다.
#   유지보수로 그 파일을 고치면 기준 시점이 저절로 앞으로 온다. --since 를 주면 모든 대상에 그 ref 를 쓴다.
#
# 사용법 (프로젝트의 저장소 안에서 실행한다. 먼저 git fetch origin 을 실행해야 원격의 최신 상태를 본다):
#   drift.sh                 gh 로 PR 라벨과 CI 시간도 읽는다.
#   drift.sh --offline       gh 를 부르지 않는다.
#   drift.sh --since <ref>   모든 대상의 기준 시점을 <ref> 로 정한다.
#   drift.sh --prs <n>       라벨을 읽을 merge 된 PR 의 수. 기본 30.
#
# 종료 코드: 0 출력을 끝냄, 2 git 저장소가 아님, 64 인자 오류
#
# macOS 의 bash 3.2 에서 돈다. 연관 배열과 mapfile 을 쓰지 않는다.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SETUP="$HERE/../../setup-code-review-layers"
TPL="$SETUP/playbook/templates"

OFFLINE=0
SINCE=""
PRS=30
while [ $# -gt 0 ]; do
  case "$1" in
    --offline) OFFLINE=1 ;;
    --since) [ $# -ge 2 ] || { echo "--since 에 ref 가 없습니다." >&2; exit 64; }; SINCE=$2; shift ;;
    --prs) [ $# -ge 2 ] && [ "$2" -gt 0 ] 2>/dev/null || { echo "--prs 에는 양의 정수를 줍니다." >&2; exit 64; }; PRS=$2; shift ;;
    *) echo "모르는 인자: $1" >&2; exit 64 ;;
  esac
  shift
done

ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "git 저장소: 아님"; exit 2; }
cd "$ROOT" || exit 2
have() { command -v "$1" >/dev/null 2>&1; }
GH=0
[ "$OFFLINE" -eq 0 ] && have gh && GH=1

DEF=$(git symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null | sed 's|^origin/||')
if [ -n "$DEF" ] && git rev-parse -q --verify "origin/$DEF^{commit}" >/dev/null; then
  REF="origin/$DEF"
else
  # 원격이 없으면 지금 checkout 을 본다. 계층 1만 설정한 저장소다.
  REF=HEAD
fi
if [ -n "$SINCE" ]; then
  git rev-parse -q --verify "$SINCE^{commit}" >/dev/null || { echo "--since 의 ref 를 풀 수 없습니다: $SINCE" >&2; exit 64; }
fi

TMP=$(mktemp -d) || exit 1
trap 'rm -rf "$TMP"' EXIT
git ls-tree -r --name-only "$REF" >"$TMP/files" 2>/dev/null
NFILES=$(wc -l <"$TMP/files" | tr -d ' ')

# ---- 도우미 ----

# base_of <경로>: 기준 시점의 commit. 파일이 REF 에 없으면 빈 값.
base_of() {
  if [ -n "$SINCE" ]; then git rev-parse "$SINCE^{commit}"; return; fi
  git log -1 --format=%H "$REF" -- "$1" 2>/dev/null
}
# show_base <경로> <base>: 기준 시점을 한 줄로 쓴다.
show_base() {
  if [ -z "$2" ]; then echo "기준 시점: 없음 ($1 이 $REF 에 없습니다)"; return; fi
  local n
  n=$(git rev-list --count "$2..$REF" 2>/dev/null || echo "?")
  echo "기준 시점: $(git log -1 --format='%h %cs %s' "$2") | 그 뒤의 commit: ${n}개"
}
in_ref() { git cat-file -e "$REF:$1" 2>/dev/null; }
# changed <base> <ERE>: 기준 시점 뒤에 바뀐 파일 가운데 ERE 에 맞는 것. "A 경로" 처럼 상태와 함께 쓴다.
changed() {
  git diff --no-renames --name-status "$1" "$REF" 2>/dev/null | awk -F '\t' -v re="$2" '$2 ~ re { print "  " $1 " " $2 }'
}
# glob2re <glob> <git|case>: glob 을 ERE 로 바꾼다.
#   git: .gitignore 처럼 읽는다. * 는 / 에 맞지 않는다. / 가 없으면 어느 폴더에서나 맞는다. 끝의 / 는 폴더다.
#   case: .github/risk-paths 처럼 sh 의 case 로 읽는다. * 는 / 에도 맞는다. 저장소 루트에 고정한다.
glob2re() {
  local g=$1 star q pre suf
  if [ "$2" = case ]; then star='.*'; q='.'; pre='^'; suf='$'
  else
    star='[^/]*'; q='[^/]'
    case "$g" in */) suf='/'; g=${g%/} ;; *) suf='(/|$)' ;; esac
    case "$g" in /*) pre='^'; g=${g#/} ;; */*) pre='^' ;; *) pre='(^|/)' ;; esac
  fi
  g=$(printf '%s' "$g" | sed -e 's/[.+(){}^$|\\]/\\&/g' -e 's|\*\*/|@DS@|g' -e 's|\*\*|@DD@|g')
  g=$(printf '%s' "$g" | sed -e "s|\*|$star|g" -e "s|?|$q|g" -e 's|@DS@|(.*/)?|g' -e 's|@DD@|.*|g')
  printf '%s%s%s' "$pre" "$g" "$suf"
}
count_re() { grep -cE -- "$1" "$TMP/files" 2>/dev/null || true; }
# 지금 맞는 파일이 0개인 경로는 둘로 나뉜다. 예전에 파일이 있다가 없어진 경로(옮김, 삭제)와,
# 처음부터 파일이 없던 경로(빌드 산출물, 앞으로 생길 폴더)다. 앞의 것만 낡았다. 그래서 이력도 센다.
hist_re() {
  [ -f "$TMP/hist" ] || git log --format= --name-only "$REF" 2>/dev/null | sed '/^$/d' | sort -u >"$TMP/hist"
  grep -cE -- "$1" "$TMP/hist" 2>/dev/null || true
}
# zero_note <glob> <git|case> <템플릿 파일>: 맞는 파일이 0개일 때 붙일 설명.
zero_note() {
  local h ign="" tpl=""
  h=$(hist_re "$(glob2re "$1" "$2")")
  if [ "$2" = git ]; then
    probe=${1%/}; probe=${probe#/}; probe=$(printf '%s' "$probe" | sed 's/\*/x/g')
    # -q 는 경로를 하나만 받는다. 폴더 패턴(끝이 /)은 그 안의 파일로 물어야 맞는다.
    { git check-ignore -q --no-index -- "$probe" 2>/dev/null || git check-ignore -q --no-index -- "$probe/x" 2>/dev/null; } && ign=", .gitignore 가 무시함"
  fi
  [ -f "$3" ] && grep -qF -- "$1" "$3" && tpl=", 템플릿의 기본값"
  if [ "$h" -gt 0 ]; then printf '  → 예전에 맞던 파일 %s개%s%s: 없어지거나 옮긴 경로입니다' "$h" "$ign" "$tpl"
  elif [ -n "$ign" ]; then printf '  → 예전에도 맞는 파일이 없음%s%s: git 이 추적하지 않는 산출물이라 0개가 정상입니다' "$ign" "$tpl"
  else printf '  → 예전에도 맞는 파일이 없음%s: 앞으로 생길 경로이거나 오타입니다' "$tpl"
  fi
}

MANIFEST_RE='(^|/)(package\.json|pubspec\.yaml|deno\.jsonc?|go\.mod|Cargo\.toml|pyproject\.toml|setup\.py|Gemfile|build\.gradle(\.kts)?|pom\.xml|composer\.json|Package\.swift|[^/]+\.csproj|mix\.exs)$'
TOOLCFG_RE='(^|/)(\.?eslint[^/]*|\.prettierrc[^/]*|prettier\.config\.[^/]+|biome\.jsonc?|tsconfig[^/]*\.json|analysis_options\.yaml|\.?ruff\.toml|setup\.cfg|tox\.ini|\.flake8|mypy\.ini|\.golangci[^/]*|\.?rustfmt\.toml|clippy\.toml|\.swiftlint\.yml|\.swiftformat|detekt[^/]*\.yml|\.rubocop\.yml|(vitest|jest)\.config\.[^/]+|pytest\.ini|melos\.yaml|pnpm-workspace\.yaml|turbo\.json|nx\.json|lerna\.json|build\.yaml)$'
LOCK_RE='(^|/)(package-lock\.json|pnpm-lock\.yaml|yarn\.lock|bun\.lockb?|pubspec\.lock|Cargo\.lock|go\.sum|poetry\.lock|uv\.lock|Gemfile\.lock|composer\.lock|Podfile\.lock|Package\.resolved|gradle\.lockfile)$'
RUN_RE='(^|/)(package\.json|pubspec\.yaml|deno\.jsonc?|README[^/]*|(docker-)?compose[^/]*\.ya?ml|Dockerfile[^/]*|Procfile|Makefile|justfile|\.env\.example|\.env\.sample|(vite|next|nuxt|astro|svelte|remix|webpack|metro|app)\.config\.[^/]+|angular\.json|app\.json|launch\.json|supabase/config\.toml|firebase\.json)$'
VERSION_RE='(^|/)(\.nvmrc|\.node-version|\.tool-versions|\.fvmrc|\.fvm/fvm_config\.json|\.python-version|rust-toolchain(\.toml)?|\.java-version|\.ruby-version|global\.json|mise\.toml|\.mise\.toml|go\.mod|package\.json|pubspec\.yaml)$'
SKIP_RE='(^|/)(node_modules|vendor|third_party|\.dart_tool|Pods)/'

echo "== 기준"
echo "저장소 루트: $ROOT"
echo "읽는 트리: $REF ($(git log -1 --format='%h %cs' "$REF")), 파일 ${NFILES}개"
[ "$REF" = HEAD ] && echo "→ origin/HEAD 가 없어서 지금 checkout 을 읽습니다."
[ -n "$SINCE" ] && echo "기준 시점: 모든 대상에 --since $SINCE"
if [ "$REF" != HEAD ]; then
  AHEAD=$(git rev-list --count "$REF..HEAD" 2>/dev/null || echo 0)
  [ "$AHEAD" -gt 0 ] && echo "→ 지금 checkout 에 $REF 에 없는 commit 이 ${AHEAD}개 있습니다. 이 출력은 $REF 를 봅니다."
fi
[ -d "$SETUP/playbook" ] || echo "→ setup-code-review-layers 스킬을 찾지 못했습니다($SETUP). 템플릿과 비교하는 줄은 '모름'으로 나옵니다."

# ---- [A] check.sh ----
echo
echo "== [A] scripts/check.sh 와 CLAUDE.md 의 '명령' 절"
CHECK=scripts/check.sh
if in_ref "$CHECK"; then
  B=$(base_of "$CHECK"); show_base "$CHECK" "$B"
  git show "$REF:$CHECK" >"$TMP/check.sh"
  echo "패키지 (manifest 가 있는 폴더. node_modules, vendor 같은 폴더는 뺌. 'check.sh 에 이름 없음'은 그 폴더 경로가 check.sh 의 어디에도 없다는 뜻입니다):"
  grep -E -- "$MANIFEST_RE" "$TMP/files" | grep -vE -- "$SKIP_RE" |
    awk '{ d=$0; sub(/\/?[^\/]*$/, "", d); if (d=="") d="."; n=$0; sub(/.*\//, "", n); m[d]=(d in m ? m[d] ", " : "") n } END { for (d in m) print d "\t" m[d] }' |
    sort | head -n 40 >"$TMP/pkgs"
  while IFS="$(printf '\t')" read -r d m; do
    if [ "$d" = . ]; then echo "  . ($m)  루트: 머리 주석의 패키지 목록과 직접 비교하세요"
    elif grep -qF -- "$d" "$TMP/check.sh"; then echo "  $d ($m)  check.sh 에 이름 있음"
    else echo "  $d ($m)  check.sh 에 이름 없음"
    fi
  done <"$TMP/pkgs"
  [ -s "$TMP/pkgs" ] || echo "  (manifest 를 찾지 못했습니다)"
  if [ -n "$B" ]; then
    echo "기준 시점 뒤에 더하거나(A) 지운(D) manifest:"
    changed "$B" "$MANIFEST_RE" | grep -E '^  [AD] ' || echo "  없음"
    echo "기준 시점 뒤에 바뀐 도구 설정:"
    changed "$B" "$TOOLCFG_RE" || true
    changed "$B" "$TOOLCFG_RE" | grep -q . || echo "  없음"
    echo "기준 시점 뒤에 바뀐 lockfile: $(changed "$B" "$LOCK_RE" | wc -l | tr -d ' ')개"
  fi
  if in_ref CLAUDE.md; then
    git show "$REF:CLAUDE.md" | grep -q '^## 명령' && echo "CLAUDE.md 의 '명령' 절: 있음" || echo "CLAUDE.md 의 '명령' 절: 없음"
  fi
else
  echo "$CHECK: $REF 에 없음  → 계층 1이 설정되지 않았습니다. setup 스킬로 설정합니다."
fi

# ---- [B] verify ----
echo
echo "== [B] .claude/skills/verify/SKILL.md"
VER=.claude/skills/verify/SKILL.md
if in_ref "$VER"; then
  B=$(base_of "$VER"); show_base "$VER" "$B"
  git show "$REF:$VER" >"$TMP/verify.md"
  echo "verify 의 줄 수: $(wc -l <"$TMP/verify.md" | tr -d ' ')"
  echo "verify 에 적힌 포트와 시작 명령 후보:"
  grep -noE '(localhost|127\.0\.0\.1):[0-9]{2,5}|PORT=[0-9]{2,5}|--port[ =][0-9]{2,5}|(npm|pnpm|yarn|bun) (run )?[a-z:-]+|flutter run[^`]*|docker compose [a-z]+|make [a-z-]+' "$TMP/verify.md" | sort -u | head -n 15 | sed 's/^/  /'
  if [ -n "$B" ]; then
    echo "기준 시점 뒤에 바뀐, 실행 방법에 닿는 파일:"
    changed "$B" "$RUN_RE" | grep -vE -- "$SKIP_RE" | head -n 30
    changed "$B" "$RUN_RE" | grep -q . || echo "  없음"
    if git diff --no-renames --name-only "$B" "$REF" -- package.json 2>/dev/null | grep -q .; then
      echo "루트 package.json 의 scripts 변화:"
      git diff "$B" "$REF" -- package.json | grep -E '^[+-][[:space:]]+"(dev|start|serve|preview|build|test)[^"]*"[[:space:]]*:' | head -n 10 | sed 's/^/  /'
    fi
    # squash merge 에서는 PR 의 마지막 commit 의 trailer 만 default branch 에 남는다(플레이북 1.6 의 예외 "squash merge").
    # 그래서 이 수는 근사다. 정확한 값은 PR 마다 gh pr view <번호> --json commits 로 본다.
    git log --format=%H "$B..$REF" 2>/dev/null | head -n 300 >"$TMP/commits"
    V=0; CR=0; NONE=0; NOTR=0; : >"$TMP/skips"
    while read -r c; do
      [ -n "$c" ] || continue
      body=$(git show -s --format=%B "$c")
      t=$(printf '%s\n' "$body" | sed -n 's/^Verification:[[:space:]]*//p' | tail -n 1)
      case "$t" in
        *verify*) V=$((V + 1)) ;;
        *code-review*) CR=$((CR + 1)) ;;
        none) NONE=$((NONE + 1)) ;;
        *) NOTR=$((NOTR + 1)) ;;
      esac
      r=$(printf '%s\n' "$body" | sed -n 's/^Skipped-Verification:[[:space:]]*//p' | head -n 1)
      [ -n "$r" ] && printf '  %s %s\n' "$(git log -1 --format='%h %cs' "$c")" "$r" >>"$TMP/skips"
    done <"$TMP/commits"
    echo "기준 시점 뒤 $REF 의 commit 표시 (최근 300개까지, squash merge 라서 근사): verify ${V} | code-review 만 ${CR} | none ${NONE} | 표시 없음 ${NOTR}"
    echo "Skipped-Verification 의 이유 (최근 10개):"
    if [ -s "$TMP/skips" ]; then head -n 10 "$TMP/skips"; else echo "  없음"; fi
  fi
else
  echo "$VER: $REF 에 없음"
  ls -d .claude/skills/verify* .claude/skills/run-* 2>/dev/null | sed 's/^/  이 checkout 에 있는 검증 skill 후보: /'
fi

# ---- [C] 리뷰 기준 ----
echo
echo "== [C] 리뷰 기준: REVIEW.md, .github/risk-paths, risk job 의 등급 예시"
if in_ref REVIEW.md; then
  B=$(base_of REVIEW.md); show_base REVIEW.md "$B"
  git show "$REF:REVIEW.md" >"$TMP/review.md"
  echo "REVIEW.md 의 경로 (아래 두 절의 \`...\` 가운데 경로로 보이는 것. 'git 이 추적하는 파일' 의 수):"
  awk '/^## /{ s=$0; next } (s ~ /보고하지 않을 것|항상 검사할 것/) && /^[[:space:]]*- / { print s "\t" $0 }' "$TMP/review.md" |
    while IFS="$(printf '\t')" read -r sec line; do
      printf '%s\n' "$line" | grep -oE '`[^` ]+`' | tr -d '`' | while read -r tok; do
        case "$tok" in */* | *\** | *.*) ;; *) continue ;; esac
        n=$(count_re "$(glob2re "$tok" git)")
        note=""; [ "$n" -eq 0 ] && note=$(zero_note "$tok" git "$TPL/REVIEW.md")
        printf '  [%s] %s  추적하는 파일 %s개%s\n' "${sec#\#\# }" "$tok" "$n" "$note"
      done
    done
  echo "추적하는 생성 파일과 lockfile 가운데 REVIEW.md 에 없는 것 (패턴, 파일 수):"
  FOUND=0
  for p in '*.g.dart' '*.freezed.dart' '*.gr.dart' '*.mocks.dart' '*.pb.dart' '*.pb.go' '*_pb2.py' '*_pb2_grpc.py' \
    '*.generated.*' '*.gen.*' '*.min.js' '*.min.css' '*.snap' '__generated__/' 'generated/' \
    package-lock.json pnpm-lock.yaml yarn.lock bun.lock bun.lockb pubspec.lock Cargo.lock go.sum poetry.lock uv.lock \
    Gemfile.lock composer.lock Podfile.lock Package.resolved gradle.lockfile; do
    n=$(count_re "$(glob2re "$p" git)")
    [ "$n" -gt 0 ] || continue
    grep -qF -- "$p" "$TMP/review.md" && continue
    echo "  $p  ${n}개"; FOUND=1
  done
  git grep -l -I -E '@generated|DO NOT EDIT|GENERATED CODE|AUTO-GENERATED|auto-generated' "$REF" -- 2>/dev/null |
    sed "s|^$REF:||" | grep -vE -- "$SKIP_RE" | awk -F/ '{ d=(NF>2 ? $1 "/" $2 "/" : (NF==2 ? $1 "/" : "(루트)")); c[d]++ } END { for (d in c) print c[d] "\t" d }' |
    sort -rn | head -n 10 >"$TMP/genmark"
  while IFS="$(printf '\t')" read -r n d; do
    grep -qF -- "$d" "$TMP/review.md" && continue
    echo "  $d  생성 표시(@generated, DO NOT EDIT)가 있는 파일 ${n}개"; FOUND=1
  done <"$TMP/genmark"
  [ "$FOUND" -eq 1 ] || echo "  없음"
else
  echo "REVIEW.md: $REF 에 없음"
fi

RP=.github/risk-paths
# 민감한 경로의 후보. 플레이북 5.1 의 high 의 뜻(로그인, 권한, 결제, 비밀값, migration, 배포, 릴리스, 자동 업데이트)에서 골랐다.
# 폴더 이름의 한 조각이 이 낱말과 같을 때만 고른다. 부분 문자열로 고르면 "authors" 같은 폴더가 걸린다.
KW='auth|authn|authz|authentication|authorization|login|signin|signup|session|sessions|oauth|sso|permission|permissions|rbac|acl|billing|payment|payments|pay|checkout|subscription|subscriptions|invoice|invoices|wallet|purchase|purchases|iap|migration|migrations|secret|secrets|credential|credentials|crypto|encryption|keychain|deploy|deployment|deployments|release|releases|infra|terraform|k8s|helm|updater|security|admin'
if in_ref "$RP"; then
  B=$(base_of "$RP"); show_base "$RP" "$B"
  git show "$REF:$RP" | tr -d '\r' >"$TMP/rp"
  : >"$TMP/high_re"
  echo "규칙마다 맞는 파일의 수 (0 이면 그 줄에 이력과 템플릿 여부를 붙입니다):"
  while read -r tier pat || [ -n "$tier" ]; do
    case "$tier" in medium | high) ;; "" | "#"*) continue ;; *) echo "  알 수 없는 등급: $tier $pat"; continue ;; esac
    re=$(glob2re "$pat" case)
    [ "$tier" = high ] && echo "$re" >>"$TMP/high_re"
    n=$(count_re "$re"); note=""; [ "$n" -eq 0 ] && note=$(zero_note "$pat" case "$TPL/.github/risk-paths")
    printf '  %s %s  %s개%s\n' "$tier" "$pat" "$n" "$note"
  done <"$TMP/rp"
  echo "민감한 경로의 후보 가운데 high 규칙에 맞지 않는 폴더 (폴더, 파일 수, 기준 시점 뒤에 생겼는지):"
  awk -F/ -v kw="^(.*[-_.])?($KW)([-_.].*)?$" 'NF > 1 { p=""; for (i = 1; i < NF; i++) { p = p $i "/"; if (tolower($i) ~ kw) { c[p]++; break } } } END { for (d in c) print d "\t" c[d] }' "$TMP/files" |
    grep -vE -- "$SKIP_RE" | sort >"$TMP/cand"
  FOUND=0
  while IFS="$(printf '\t')" read -r d n; do
    # 폴더의 파일 하나를 high 규칙에 맞춰 본다. 규칙이 폴더 단위(<폴더>/*)라서 파일 하나로 판단한다.
    sample=$(awk -v d="$d" 'index($0, d) == 1 { print; exit }' "$TMP/files")
    covered=0
    if [ -s "$TMP/high_re" ]; then
      while read -r re; do printf '%s\n' "$sample" | grep -qE -- "$re" && { covered=1; break; }; done <"$TMP/high_re"
    fi
    [ "$covered" -eq 1 ] && continue
    new=""
    [ -n "$B" ] && ! git cat-file -e "$B:${d%/}" 2>/dev/null && new="  기준 시점 뒤에 생김"
    echo "  $d  ${n}개$new"; FOUND=1
  done <"$TMP/cand"
  [ "$FOUND" -eq 1 ] || echo "  없음"
else
  echo "$RP: $REF 에 없음  → 계층 5가 설정되지 않았습니다."
fi

WF=.github/workflows/claude-code-review.yml
if in_ref "$WF"; then
  git show "$REF:$WF" >"$TMP/wf"
  if [ -f "$TPL/$WF" ]; then
    if cmp -s "$TPL/$WF" "$TMP/wf"; then echo "$WF: 템플릿과 같음"; else echo "$WF: 템플릿과 다름 (프로젝트가 고쳤거나 옛 템플릿입니다)"; fi
  fi
  echo "risk job 의 등급 예시:"
  grep -E '^[[:space:]]+- (high|medium|low):' "$TMP/wf" | sed 's/^[[:space:]]*/  /'
  if [ "$GH" -eq 1 ]; then
    if gh pr list --state merged --limit "$PRS" --json number,labels,files \
      --jq '.[] | [(.number|tostring), ([.labels[].name | select(startswith("risk:"))] | join(",")), ([.files[].path] | join(" "))] | @tsv' >"$TMP/prs" 2>/dev/null; then
      echo "merge 된 PR $(wc -l <"$TMP/prs" | tr -d ' ')개의 risk 라벨: $(cut -f2 "$TMP/prs" | sed 's/^$/(없음)/' | sort | uniq -c | awk '{ printf "%s %s개  ", $2, $1 }')"
      echo "risk:low 인데 민감한 경로의 후보를 바꾼 PR:"
      FOUND=0
      while IFS="$(printf '\t')" read -r num lab fl; do
        [ "$lab" = risk:low ] || continue
        hit=$(printf '%s\n' $fl | awk -F/ -v kw="^(.*[-_.])?($KW)([-_.].*)?$" '{ for (i = 1; i < NF; i++) if (tolower($i) ~ kw) { print; break } }' | head -n 3 | tr '\n' ' ')
        [ -n "$hit" ] && { echo "  #$num  $hit"; FOUND=1; }
      done <"$TMP/prs"
      [ "$FOUND" -eq 1 ] || echo "  없음"
    else
      echo "merge 된 PR 의 라벨: gh 로 읽지 못했습니다."
    fi
  fi
fi

# ---- [D] CI 와 commit gate ----
echo
echo "== [D] CI 와 commit gate"
ACT=.github/actions/setup/action.yml
if in_ref "$ACT"; then
  B=$(base_of "$ACT"); show_base "$ACT" "$B"
  echo "setup action 의 버전 줄:"
  git show "$REF:$ACT" | grep -nE -i 'version|uses:' | head -n 15 | sed 's/^/  /'
  if [ -n "$B" ]; then
    echo "기준 시점 뒤에 바뀐 버전 파일:"
    changed "$B" "$VERSION_RE" | grep -vE -- "$SKIP_RE" | head -n 20
    changed "$B" "$VERSION_RE" | grep -q . || echo "  없음"
  fi
  echo "지금의 버전 파일 (내용의 앞 3줄):"
  for f in .nvmrc .node-version .tool-versions .fvmrc .fvm/fvm_config.json .python-version rust-toolchain rust-toolchain.toml .java-version .ruby-version global.json mise.toml .mise.toml; do
    in_ref "$f" && echo "  $f: $(git show "$REF:$f" | head -n 3 | tr '\n' ' ')"
  done
  in_ref package.json && git show "$REF:package.json" | grep -E '"(packageManager|node|pnpm|npm|yarn)"[[:space:]]*:' | head -n 5 | sed 's/^[[:space:]]*/  package.json: /'
  in_ref go.mod && git show "$REF:go.mod" | grep -E '^(go|toolchain) ' | sed 's/^/  go.mod: /'
  in_ref pubspec.yaml && git show "$REF:pubspec.yaml" | grep -E '^[[:space:]]+(sdk|flutter):[[:space:]]*["'"'"'^>=0-9]' | head -n 3 | sed 's/^[[:space:]]*/  pubspec.yaml: /'
else
  echo "$ACT: $REF 에 없음"
fi

TCI=.github/workflows/trunk-ci.yml
if in_ref "$TCI"; then
  echo "trunk-ci.yml 의 검사 job 의 러너: $(git show "$REF:$TCI" | sed -n '/^  check:/,/^  issue:/s/^[[:space:]]*runs-on:[[:space:]]*//p' | tr '\n' ' ')(ci.yml 과 같아야 합니다. 플레이북 2.5)"
  # 열린 issue 는 merge 뒤 trunk 가 깨진 채로 있다는 뜻이다(trunk-based-rules.md 10절).
  if [ "$GH" -eq 1 ]; then
    n=$(gh issue list --state open --search "trunk CI 실패 in:title" --json number --jq 'length' 2>/dev/null || echo '?')
    echo "열린 trunk CI 실패 issue: ${n}개"
  fi
else
  echo "$TCI: $REF 에 없음  → 1.9.0 에서 더한 파일입니다(T, ci 묶음)."
fi

CI=.github/workflows/ci.yml
if in_ref "$CI"; then
  echo "ci.yml 의 러너: $(git show "$REF:$CI" | sed -n 's/^[[:space:]]*runs-on:[[:space:]]*//p' | sort -u | tr '\n' ' ')| timeout-minutes: $(git show "$REF:$CI" | sed -n 's/^[[:space:]]*timeout-minutes:[[:space:]]*//p' | sort -u | tr '\n' ' ')"
  if [ "$GH" -eq 1 ]; then
    if gh run list --workflow ci.yml --limit 20 --json databaseId,conclusion --jq '.[] | [(.databaseId|tostring), .conclusion] | @tsv' >"$TMP/runs" 2>/dev/null && [ -s "$TMP/runs" ]; then
      echo "최근 ci 실행 $(wc -l <"$TMP/runs" | tr -d ' ')개의 결과: $(cut -f2 "$TMP/runs" | sed 's/^$/진행 중/' | sort | uniq -c | awk '{ printf "%s %s개  ", $2, $1 }')"
      : >"$TMP/jobs"
      for id in $(awk -F '\t' '$2 == "success" { print $1 }' "$TMP/runs" | head -n 5); do
        gh run view "$id" --json jobs --jq '.jobs[] | select(.startedAt != null and .completedAt != null) | [.name, ((.completedAt | fromdateiso8601) - (.startedAt | fromdateiso8601) | tostring)] | @tsv' >>"$TMP/jobs" 2>/dev/null
      done
      if [ -s "$TMP/jobs" ]; then
        echo "성공한 실행 5개까지의 job 시간 (초, 가장 김):"
        sort -t "$(printf '\t')" -k1,1 -k2,2n "$TMP/jobs" | awk -F '\t' '{ m[$1]=$2 } END { for (j in m) printf "  %s %s\n", j, m[j] }' | sort
      fi
    else
      echo "ci 실행 기록: gh 로 읽지 못했거나 없습니다."
    fi
  fi
fi

HOOK=.githooks/commit-msg
COMMON=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
LOG="$COMMON/claude-verification/gate.log"
if in_ref "$HOOK"; then
  echo "commit gate 의 DEFAULT_MODE: $(git show "$REF:$HOOK" | sed -n 's/^DEFAULT_MODE=//p' | head -n 1)"
  first=$(git log --reverse --format='%h %cs' "$REF" -- "$HOOK" 2>/dev/null | head -n 1)
  echo "commit-msg 를 처음 넣은 commit: ${first:-모름}"
  echo "core.hooksPath (이 clone): $(git config core.hooksPath || echo '설정 안 됨')"
  if [ -f "$LOG" ]; then
    echo "gate.log: $(wc -l <"$LOG" | tr -d ' ')줄, $(head -n 1 "$LOG" | cut -f1) ~ $(tail -n 1 "$LOG" | cut -f1)"
    echo "  결과별 수: $(cut -f3 "$LOG" | sort | uniq -c | awk '{ printf "%s %s개  ", $2, $1 }')"
    echo "  최근 would-block 과 blocked 10줄 (시각, 결과, commit 제목):"
    awk -F '\t' '$3 == "would-block" || $3 == "blocked" { print "    " $1 "  " $3 "  " $5 }' "$LOG" | tail -n 10
  else
    echo "gate.log: 없음 (이 clone 에서 기록이 없는 Claude 세션의 commit 이 없었거나 gate 가 꺼져 있습니다)"
  fi
else
  echo "$HOOK: $REF 에 없음"
fi

# ---- [E] review-rules ----
echo
echo "== [E] review-rules skill"
RR=.claude/skills/review-rules/SKILL.md
if in_ref "$RR"; then
  if [ -f "$TPL/skills/review-rules.md" ]; then
    git show "$REF:$RR" >"$TMP/rr"
    if cmp -s "$TPL/skills/review-rules.md" "$TMP/rr"; then echo "$RR: 있음 (템플릿과 같음)"; else echo "$RR: 있음 (템플릿과 다름)"; fi
  else
    echo "$RR: 있음"
  fi
else
  echo "$RR: $REF 에 없음  → 옛 템플릿으로 설정한 저장소입니다. setup 스킬의 '템플릿을 새 판으로 바꾸기' 로 넣습니다."
fi
