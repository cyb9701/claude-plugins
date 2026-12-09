#!/usr/bin/env bash
# 런타임 검증 실행 환경 점검.
#
# 4단계(런타임 검증)가 화면을 조작하기 전에, 조작할 대상(개발 서버, 시뮬레이터·에뮬레이터)과 조작 도구가 준비됐는지 판정한다.
# 호스트(Orca, Paseo, Claude desktop, 터미널)를 가리지 않는다. 호스트 이름이 아니라 실제로 있는 도구와 기기를 본다.
# 읽기만 한다. 서버를 띄우거나 기기를 켜지 않는다(adb 가 꺼져 있으면 `adb devices` 가 adb 서버를 띄우는 것만 예외다). 띄우는 일은 사용자에게 요청하고, 사용자가 고르면 러너가 scripts/launch.sh 로 한다(references/launch-request.md).
# 단, ego CLI 는 ego lite 앱이 꺼져 있으면 앱을 띄울 수 있다(CLI 의 오류 문구 근거, 미실측).
# 사용자가 "실행했다"고 답하거나 러너가 띄운 뒤에는 이 스크립트로 다시 확인한다. 말이나 launch.sh 의 종료 코드만 믿고 진행하지 않기 위해서다.
#
# 사용: check-env.sh web <port> [--wait <초>]
#         → ego 상태 + 개발 서버 응답 + 서버가 이 저장소에서 떴는지
#       check-env.sh mobile [--device <UDID|serial>] [--wait <초>]
#         → 이 컴퓨터에서 쓸 수 있는 iOS 시뮬레이터·Android 에뮬레이터와 셸로 알 수 있는 조작 도구(adb, Orca 터미널).
#           MCP 도구(Claude desktop iOS 시뮬레이터, Dart MCP)는 셸에서 보이지 않으므로 러너가 ToolSearch 로 따로 본다(references/mobile.md 1절).
#           --device 는 UDID, serial, AVD 이름 중 하나다. --device 가 있으면 그 기기가 켜져 있을 때(Android 는 부팅 완료 boot=1), 없으면 켜진 시뮬레이터·에뮬레이터가 하나라도 있을 때 READY=yes 다.
#       --wait: 준비될 때까지 최대 <초> 동안 서버·기기를 다시 확인한다. 확인 사이에 3초 쉰다. 첫 컴파일이나 부팅을 기다릴 때 쓴다.
#               마지막 확인이 끝날 때까지 <초> 보다 몇 초 더 걸릴 수 있다(curl 최대 10초, ego 최대 10초).
# web 의 server=up 줄에는 url= 이 있다. https 로만 응답하는 서버이면 https 주소다. 4단계는 이 주소로 연다.
# 출력: key=value 줄. 마지막 줄은 READY=yes 또는 READY=no 다.
# 종료 코드: 0 = 준비됨, 1 = 준비 안 됨, 2 = 사용법 오류
set -uo pipefail

usage() {
  echo "사용: check-env.sh web <port> [--wait <초>] | check-env.sh mobile [--device <UDID|serial>] [--wait <초>]" >&2
  exit 2
}

# ego 상태.
# 웹 화면 조작의 1순위 도구다. 2순위 도구가 있을 수 있으므로 READY 판정에는 넣지 않는다.
# profiles() 는 ego lite 앱에 실제로 연결해야 답한다. 정상이면 0.2초 안에 끝난다(실측).
# 앱이 응답하지 않아 멈추는 경우를 대비해 10초 뒤 끊는다. macOS 에는 timeout 명령이 없어 직접 구현한다.
# stdin 을 /dev/null 로 닫는다. 열려 있으면 `ego-browser nodejs -e` 가 입력을 기다리며 멈춘다(실측).
report_ego() {
  if ! command -v ego-browser >/dev/null 2>&1; then
    echo "ego=not-installed"
    return
  fi
  local out_file
  out_file="$(mktemp)"
  ego-browser nodejs -e 'console.log("EGO_OK " + (await profiles()).length)' </dev/null >"$out_file" 2>&1 &
  local pid=$!
  # 0.2초 간격으로 최대 50번(10초) 확인한다. 1초 간격이면 정상일 때도 1초를 버린다.
  local tries=0
  while kill -0 "$pid" 2>/dev/null && [ "$tries" -lt 50 ]; do
    sleep 0.2
    tries=$((tries + 1))
  done
  if kill -0 "$pid" 2>/dev/null; then
    kill "$pid" 2>/dev/null
    echo "ego=unreachable reason=timeout"
  elif grep -q '^EGO_OK' "$out_file"; then
    # API 계약의 기준은 앱 버전이 아니라 사용 가이드 버전이다. 둘은 따로 올라간다.
    # web.md 는 guide 의 major.minor 로 전체 가이드를 다시 읽을지 정한다. 첫 줄만 읽으므로 0.1초 안에 끝난다(실측).
    local guide
    guide="$(ego-browser skill </dev/null 2>/dev/null | head -1 | sed -n 's/.*usage guide v\([0-9][0-9.]*\).*/\1/p')"
    echo "ego=ready version=$(ego-browser --version 2>&1 | head -1 | awk '{print $2}') guide=${guide:-unknown}"
  else
    # 300자까지 남긴다. ego 의 샌드박스 안내("…agent sandbox. Retry with Full Access…")는 120자 뒤에 있다.
    echo "ego=unreachable reason=$(tr '\n' ' ' <"$out_file" | cut -c1-300)"
  fi
  rm -f "$out_file"
}

check_web() {
  local port="$1"

  # 응답 코드가 000 이 아니면 서버가 떠 있다. 404, 500 도 "떠 있음"이다. 오류 화면의 판정은 4단계가 한다.
  local code
  # -q: ~/.curlrc 를 읽지 않는다. --noproxy: http_proxy 가 있어도 localhost 를 프록시로 보내지 않는다.
  # 프록시로 가면 서버가 꺼져 있어도 프록시의 응답 코드(502 등)를 받아 server=up 이 된다(실측: curl 이 http_proxy 로 접속했다).
  code="$(curl -q -s -o /dev/null -w '%{http_code}' --noproxy '*' --max-time 5 "http://localhost:${port}/" 2>/dev/null)"
  code="${code:-000}"
  local scheme="http"
  if [ "$code" = "000" ]; then
    # https 로만 듣는 개발 서버(vite 의 basicSsl, next dev --experimental-https 등)는 http 요청에 응답하지 않는다.
    # 그대로 두면 http=000 이 계속되어 떠 있는 서버를 READY=no 로 본다. 개발용 인증서는 자체 서명이라 -k 를 준다.
    local scode
    scode="$(curl -q -s -k -o /dev/null -w '%{http_code}' --noproxy '*' --max-time 5 "https://localhost:${port}/" 2>/dev/null)"
    if [ -n "$scode" ] && [ "$scode" != "000" ]; then
      code="$scode"
      scheme="https"
    fi
  fi

  local pid
  pid="$(lsof -nP -iTCP:"$port" -sTCP:LISTEN -t 2>/dev/null | head -1)"
  if [ -z "$pid" ] && [ "$code" = "000" ]; then
    echo "server=down port=$port"
    echo "READY=no"
    return 1
  fi

  # 프로세스 이름도 남긴다. Docker 같은 프록시가 포트를 들으면 cwd 가 서버의 작업 디렉터리가 아니다(launch-request.md 1절).
  local cwd="" proc=""
  if [ -n "$pid" ]; then
    cwd="$(lsof -a -p "$pid" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p' | head -1)"
    proc="$(ps -p "$pid" -o comm= 2>/dev/null | awk -F/ '{print $NF}')"
  fi

  # 다른 worktree 에서 띄운 서버는 이번 변경이 아닌 다른 코드를 실행한다. 재사용하면 엉뚱한 코드를 검증한다.
  # 끝에 / 를 붙여 비교한다. feature-x 와 feature-x2 같은 접두사를 같은 경로로 오판하지 않기 위해서다.
  # 프록시(Docker, SSH 포워딩)가 들으면 cwd 는 서버의 작업 디렉터리가 아니므로 판정하지 않는다(launch-request.md 1절).
  local match="unknown"
  case "$proc:$cwd" in
    com.docker*:* | vpnkit*:* | ssh:* | *:/ | *:) ;;
    *)
      case "$cwd/" in
        "$repo_root"/*)
          # 저장소 안에 만든 worktree(.claude/worktrees/…)도 접두사가 같다. 그 작업 트리의 루트로 한 번 더 가린다.
          # 경로가 없으면 지워진 worktree 에서 계속 도는 서버다(lsof 는 지워진 경로를 그대로 보여 준다). 옛 코드를 실행한다.
          # git 이 경로를 읽지 못하면(권한 등) 판정하지 않는다. 실패를 yes 로 넘기면 다른 작업 트리의 서버를 재사용한다.
          local top
          top="$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null)"
          if [ ! -d "$cwd" ]; then
            match="no"
          elif [ -z "$top" ]; then
            match="unknown"
          elif [ "$top" = "$repo_root" ]; then
            match="yes"
          else
            match="no"
          fi
          ;;
        *) match="no" ;;
      esac
      ;;
  esac

  echo "server=up port=$port http=$code url=${scheme}://localhost:${port}/ pid=${pid:-?} proc=${proc:-?} cwd=${cwd:-?} this_repo=$match"
  if [ "$code" = "000" ]; then
    # 포트는 열려 있지만 응답이 없다. 아직 컴파일 중이거나 멈춘 상태다.
    echo "note=포트는 열려 있지만 HTTP 응답이 없다"
    echo "READY=no"
    return 1
  fi
  if [ "$match" = "no" ]; then
    echo "note=다른 경로에서 띄운 서버다. 재사용하지 않는다"
    echo "READY=no"
    return 1
  fi
  if [ "$match" = "unknown" ]; then
    # 샌드박스나 권한 때문에 서버 프로세스를 못 찾은 경우다. 다른 worktree 의 서버일 수 있으므로 보고에 남긴다.
    echo "note=서버 작업 디렉터리 미확인. 최종 보고에 '서버 경로 미확인'을 쓴다"
  fi
  echo "READY=yes"
  return 0
}

# Android SDK 도구는 PATH 에 없는 경우가 많다(Android Studio 기본 설치는 PATH 를 건드리지 않는다). SDK 위치까지 찾는다.
find_sdk_tool() {
  local name="$1" sub="$2" root
  if command -v "$name" >/dev/null 2>&1; then command -v "$name"; return 0; fi
  for root in "${ANDROID_HOME:-}" "${ANDROID_SDK_ROOT:-}" "$HOME/Library/Android/sdk" "$HOME/Android/Sdk"; do
    [ -n "$root" ] && [ -x "$root/$sub/$name" ] && { echo "$root/$sub/$name"; return 0; }
  done
  return 1
}

# 기기 목록을 한 번에 출력하고, READY 판정에 쓸 켜진 기기 ID 를 마지막 줄 "ON <id …>" 로 넘긴다.
list_mobile() {
  if xcrun simctl help >/dev/null 2>&1; then
    echo "ios=ok"
    local ios_json
    # 목록을 읽지 못하면(샌드박스, CoreSimulator 오류) 기기가 없는 것과 구분해 알린다. 없는 기기를 띄워 달라고 요청하지 않기 위해서다.
    if ! ios_json="$(xcrun simctl list devices available -j 2>&1)"; then
      echo "ios_list=error reason=$(echo "$ios_json" | tr '\n' ' ' | cut -c1-200)"
    else
    echo "$ios_json" | python3 -c '
import json, sys
data = json.load(sys.stdin).get("devices", {})
booted, pick = [], None
def ver(rt):
    try:
        return tuple(int(x) for x in rt.rsplit(".", 1)[-1].split("-")[1:])
    except Exception:
        return ()
for runtime, devices in sorted(data.items(), key=lambda kv: ver(kv[0]), reverse=True):
    if "iOS" not in runtime:
        continue
    rt = runtime.rsplit(".", 1)[-1]
    for d in devices:
        line = "udid=" + d["udid"] + " name=" + d["name"].replace(" ", "_") + " runtime=" + rt
        if d.get("state") == "Booted":
            booted.append(line)
        elif pick is None and d["name"].startswith("iPhone"):
            pick = line
for line in booted:
    print("ios_device=booted " + line)
# 켜진 기기가 없을 때만 켤 후보 하나를 낸다. 최신 런타임의 iPhone 이다. 이름이 아니라 UDID 로 가리킨다(같은 이름이 여러 런타임에 있다).
if not booted and pick:
    print("ios_pick=shutdown " + pick)
' 2>/dev/null || echo "ios_list=error reason=parse"
    fi
  else
    echo "ios=no-xcode"
  fi

  local adb emu
  if adb="$(find_sdk_tool adb platform-tools)"; then
    echo "android=ok adb=$adb"
    # 실제 휴대폰(kind=physical)도 목록에 나온다. 사용자의 개인 기기일 수 있어 사용자가 고를 때만 쓴다(references/mobile.md).
    local adb_out
    if ! adb_out="$("$adb" devices -l 2>&1)"; then
      echo "android_list=error reason=$(echo "$adb_out" | tr '\n' ' ' | cut -c1-200)"
    fi
    # adb 서버를 새로 띄우면 "* daemon …" 줄이 목록 머리 앞에 붙는다. 머리 줄 뒤만 읽는다.
    echo "$adb_out" | awk '/^List of devices attached/ { on = 1; next } on && NF >= 2 {
      model = "?"; for (i = 3; i <= NF; i++) if ($i ~ /^model:/) model = substr($i, 7)
      kind = ($1 ~ /^emulator-/) ? "emulator" : "physical"
      state = ($2 == "device") ? "online" : $2
      print "android_device=" state " serial=" $1 " model=" model " kind=" kind
    }' | while read -r line; do
      # online 은 adb 가 붙었다는 뜻일 뿐이다. 에뮬레이터는 그 뒤에도 한참 부팅 중이고, 그때 앱을 띄우면 설치가 실패한다.
      case "$line" in
        android_device=online*)
          local serial boot avd
          serial="$(echo "$line" | sed 's/.* serial=\([^ ]*\).*/\1/')"
          # stdin 을 닫는다. adb shell 이 루프의 입력을 읽어 다음 기기 줄을 삼키지 않게 하기 위해서다.
          boot="$("$adb" -s "$serial" shell getprop sys.boot_completed </dev/null 2>/dev/null | tr -d '\r')"
          avd=""
          case "$serial" in
            # 사용자가 AVD 이름으로 기기를 골랐을 때 serial 과 이어 주려고 AVD 이름을 붙인다.
            emulator-*) avd="$("$adb" -s "$serial" emu avd name </dev/null 2>/dev/null | head -1 | tr -d '\r')" ;;
          esac
          echo "$line boot=${boot:-0}${avd:+ avd=$avd}" ;;
        *) echo "$line" ;;
      esac
    done
  else
    echo "android=no-adb"
  fi
  if emu="$(find_sdk_tool emulator emulator)"; then
    echo "android_emulator=$emu"
    "$emu" -list-avds 2>/dev/null | grep -v '^INFO' | sed 's/^/android_avd=/'
  fi

  # Orca emulator 는 Orca 터미널 안에서만 그 worktree 의 기기를 붙잡는다. 다른 호스트에서는 none 이다.
  if [ -n "${ORCA_WORKTREE_ID:-}" ] && command -v "${ORCA_CLI_COMMAND:-orca}" >/dev/null 2>&1; then
    echo "orca=terminal"
  else
    echo "orca=none"
  fi
}

check_mobile() {
  local out
  out="$(list_mobile)"
  echo "$out"
  local on
  on="$(echo "$out" | sed -n -e 's/^ios_device=booted udid=\([^ ]*\).*/\1/p' -e 's/^android_device=online serial=\([^ ]*\).* kind=emulator boot=1.*/\1/p')"
  if [ -n "$device" ]; then
    # 사용자가 고른 기기는 실제 휴대폰이어도 된다. 그래서 kind 를 가리지 않고 online 이면 켜진 것으로 본다.
    # Android 는 serial 이나 AVD 이름(avd=) 어느 쪽으로 골라도 찾는다.
    if echo "$out" | grep -Eq "^ios_device=booted udid=$device |^android_device=online serial=$device .* boot=1( |\$)|^android_device=online .* boot=1 avd=$device\$"; then
      echo "READY=yes"; return 0
    fi
    echo "note=고른 기기 $device 가 켜져 있지 않다"
    echo "READY=no"; return 1
  fi
  if [ -n "$on" ]; then
    # 앱이 떠 있는지는 여기서 보지 않는다. Flutter 는 Dart MCP 로, 그 밖은 화면으로 본다(references/mobile.md 2절).
    echo "note=앱 실행 여부는 확인하지 않았다"
    echo "READY=yes"; return 0
  fi
  echo "READY=no"; return 1
}

target="${1:-}"
[ -n "$target" ] || usage
shift

port=""
if [ "$target" = "web" ]; then
  # 0 이나 65535 를 넘는 값은 서버가 꺼진 것처럼 보이게 해 사용자에게 엉뚱한 실행 요청이 가거나 러너가 엉뚱한 포트로 띄운다. 사용법 오류로 막는다.
  [ "$#" -ge 1 ] && [[ "$1" =~ ^[0-9]+$ ]] && [ "$((10#$1))" -ge 1 ] && [ "$((10#$1))" -le 65535 ] || usage
  port="$1"
  shift
  # 서버가 이 저장소의 것인지 비교할 기준이다. 저장소 밖에서 실행하면 기준이 없으므로 사용법 오류로 끝낸다.
  repo_root="$(git rev-parse --show-toplevel 2>/dev/null)" || {
    echo "check-env.sh: 검사 대상 저장소 안에서 실행한다(cd \"<저장소 루트>\" &&)." >&2
    exit 2
  }
elif [ "$target" != "mobile" ]; then
  usage
fi

device=""
if [ "$target" = "mobile" ] && [ "${1:-}" = "--device" ]; then
  [ "$#" -ge 2 ] || usage
  device="$2"
  shift 2
fi

wait_sec=0
if [ "$#" -gt 0 ]; then
  [ "$1" = "--wait" ] && [ "$#" -eq 2 ] || usage
  [[ "$2" =~ ^[0-9]+$ ]] || usage
  wait_sec=$((10#$2))  # 08 을 8진수로 읽지 않게 한다
fi

run_check() {
  if [ "$target" = "web" ]; then check_web "$port"; else check_mobile; fi
}

deadline=$(( $(date +%s) + wait_sec ))
# ego 는 READY 판정에 들지 않으므로 처음에 한 번만 본다. 그 시간은 서버가 뜨기를 기다리는 시간과 겹친다.
# 루프 안에서 보면 ego 가 멈췄을 때 확인 간격이 3초에서 13초로 늘어난다(report_ego 의 10초 timeout).
# timeout 으로 kill 한 작업의 "Terminated: 15" 알림이 stderr 에 찍히지 않게 서브셸의 stderr 를 버린다.
# kill 뒤 wait 로 거두면 TERM 을 늦게 처리하는 ego 를 끝까지 기다려 10초 제한이 무너진다(실측 25초).
[ "$target" = "web" ] && ( report_ego ) 2>/dev/null
# 기다리는 동안에는 결과를 모아 두고 마지막 결과만 출력한다. 3초마다 같은 줄이 쌓이지 않게 하기 위해서다.
while :; do
  out="$(run_check)"
  status=$?
  if [ "$status" -eq 0 ] || [ "$(date +%s)" -ge "$deadline" ]; then
    echo "$out"
    exit "$status"
  fi
  sleep 3
done
