#!/bin/bash
# put-token.sh: Claude 구독 토큰을 GitHub 저장소의 secret CLAUDE_CODE_OAUTH_TOKEN 에 넣는다.
#
# 사람이 Claude Code 밖의 터미널 창에서 직접 실행한다. Claude 는 토큰을 다루지 않는다(플레이북 3.2).
# 플레이북 3.2 설정 절차의 1–3번(App 설치, claude setup-token, secret 넣기)과 "토큰을 넣는 방법"의 1–5번
# (숨긴 입력, 접두어 확인, 동작 확인, stdin 으로 넣기, 지우기)을 명령 하나로 묶었다. 사람이 다섯 줄을 따로 입력하면 순서를 건너뛰거나 토큰을 명령줄에 붙여 넣기 쉽다.
#
# 토큰이 남지 않는 곳: 명령줄 인자(ps), 셸 기록, 파일, Claude Code 의 대화.
# 토큰이 남을 수 있는 곳: claude setup-token 이 출력한 터미널 화면, 클립보드. 끝에 클립보드를 비운다(macOS).
#
# 사용법:
#   put-token.sh <소유자>/<저장소>                  claude setup-token 부터 실행한다.
#   put-token.sh <소유자>/<저장소> --have-token     이미 만든 토큰을 넣는다. setup-token 을 건너뛴다.
# 종료 코드: 0 성공, 1 실패, 2 터미널이 아님, 64 사용법 오류, 130 사용자가 중단함
set -u

REPO=""
RUN_SETUP=1
for a in "$@"; do
  case "$a" in
    --have-token) RUN_SETUP=0 ;;
    -h | --help) awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print } /^set -u/ { exit }' "$0"; exit 0 ;;
    */*) REPO=$a ;;
    *) echo "put-token.sh: 모르는 인자: $a" >&2; exit 64 ;;
  esac
done
[ -n "$REPO" ] || { echo "사용법: put-token.sh <소유자>/<저장소> [--have-token]" >&2; exit 64; }

# Claude Code 의 ! 입력으로 실행하면 read 가 입력을 받지 못해서 빈 값이 secret 에 들어간다(플레이북 3.2, 테스트).
# 그 경우 setup-token 의 출력(토큰)도 대화에 남는다. 그래서 터미널이 아니면 아무것도 하지 않고 멈춘다.
if [ ! -t 0 ] || [ ! -t 1 ]; then
  echo "터미널 창에서 직접 실행하세요. Claude Code 의 ! 입력이나 파이프로는 실행하지 않습니다." >&2
  echo "(! 입력에서는 토큰이 대화에 남고, 빈 값이 secret 에 들어갑니다. 플레이북 3.2)" >&2
  exit 2
fi

for c in gh claude; do
  command -v "$c" >/dev/null 2>&1 || { echo "$c 가 PATH 에 없습니다." >&2; exit 1; }
done
if ! gh repo view "$REPO" --json name >/dev/null 2>&1; then
  echo "gh 로 $REPO 를 읽지 못했습니다. 'gh auth status' 와 저장소 이름을 확인하세요." >&2
  exit 1
fi

T=""
cleanup() { T=""; unset T; }
# INT 와 TERM 에서 exit 하지 않으면 Ctrl-C 를 눌러도 read 가 계속 기다리고 다음 단계로 넘어간다.
trap cleanup EXIT
# 토큰을 입력하는 중(read -s)에 중단하면 터미널의 echo 가 꺼진 채로 남는다. 그래서 되돌린다.
trap 'cleanup; stty echo 2>/dev/null; echo; echo "중단했습니다." >&2; exit 130' INT TERM

# App 설치 여부는 사용자의 gh 토큰으로 조회할 수 없다(GET /user/installations 는 App 토큰만 받는다). 그래서 사람에게 묻는다.
echo "[1/5] Claude GitHub App 을 $REPO 에 설치하세요: https://github.com/apps/claude"
printf '      설치했으면(이미 설치했어도) Enter 를 누르세요. '
# 입력이 닫히면(Ctrl-D) 승인하지 않은 것으로 보고 멈춘다.
read -r _ || { echo; echo "입력이 닫혀서 멈췄습니다." >&2; exit 1; }
if [ "$RUN_SETUP" -eq 1 ]; then
  echo "[2/5] claude setup-token 을 실행합니다. 브라우저에서 승인하면 토큰(sk-ant-oat01-...)이 나옵니다. 토큰을 복사하세요."
  claude setup-token || { echo "claude setup-token 이 실패했습니다." >&2; exit 1; }
  echo
fi

printf '[3/5] 토큰을 붙여 넣고 Enter 를 누르세요. 화면에 보이지 않습니다: '
IFS= read -rs T
echo

# 앞 13글자를 확인한다(플레이북 3.2 의 2번). 아래 오류는 3.2 의 "인증 오류의 뜻"에 있는 원인이다.
case "$T" in
  "") echo "값이 비어 있습니다. 아무것도 넣지 않았습니다." >&2; exit 1 ;;
  sk-ant-oat01-*) ;;
  *) echo "앞 13글자가 sk-ant-oat01- 가 아닙니다(길이 ${#T}). 'export ...=' 줄이나 따옴표를 함께 복사했는지 보세요. 아무것도 넣지 않았습니다." >&2; exit 1 ;;
esac
case "$T" in
  *[[:space:]]* | *\"* | *\'*) echo "토큰에 공백, 줄바꿈, 따옴표가 있습니다. 토큰만 다시 복사하세요. 아무것도 넣지 않았습니다." >&2; exit 1 ;;
esac

echo "[4/5] 토큰이 동작하는지 확인합니다(claude -p, 구독 사용량을 조금 씁니다)."
# 문서의 인증 우선순위에서 클라우드 제공자(CLAUDE_CODE_USE_BEDROCK/VERTEX/FOUNDRY), ANTHROPIC_AUTH_TOKEN,
# ANTHROPIC_API_KEY, 설정의 apiKeyHelper 는 CLAUDE_CODE_OAUTH_TOKEN 보다 먼저 쓰인다. 남아 있으면 틀린 토큰도 통과한다.
# 환경 변수는 서브셸에서 지운다. 설정 파일의 apiKeyHelper 와 env 의 값은 지우지 못한다. 그 경우는 이 확인을 믿지 않는다.
# env -u 로 지우지 않는다. 토큰이 env 의 명령줄 인자에 남는다.
if ! (unset ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN CLAUDE_CODE_USE_BEDROCK CLAUDE_CODE_USE_VERTEX CLAUDE_CODE_USE_FOUNDRY; CLAUDE_CODE_OAUTH_TOKEN="$T" claude -p "ok") >/dev/null 2>&1; then
  echo "이 토큰으로 claude -p 가 실패했습니다. 아무것도 넣지 않았습니다. claude setup-token 으로 새 토큰을 만드세요." >&2
  exit 1
fi

echo "[5/5] $REPO 의 secret CLAUDE_CODE_OAUTH_TOKEN 에 넣습니다."
# 값은 stdin 으로만 넘긴다. --body 로 넘기면 명령줄 인자에 남는다. printf '%s' 는 줄바꿈을 붙이지 않는다.
if ! printf '%s' "$T" | gh secret set CLAUDE_CODE_OAUTH_TOKEN --repo "$REPO"; then
  echo "gh secret set 이 실패했습니다. 저장소의 admin 권한이 필요합니다." >&2
  exit 1
fi
cleanup

if command -v pbcopy >/dev/null 2>&1; then
  pbcopy </dev/null
  echo "클립보드를 비웠습니다."
fi
echo
# 이름이 같은 secret 만 본다. CLAUDE_CODE_OAUTH_TOKEN_OLD 같은 이름은 맞지 않게 한다.
gh secret list --repo "$REPO" | grep -E '^CLAUDE_CODE_OAUTH_TOKEN([[:space:]]|$)' || true
echo "끝났습니다. 터미널 화면에 토큰이 남아 있으면 지우세요(macOS Terminal, iTerm2: Cmd+K)."
