#!/usr/bin/env bash
# 런타임 검증에 필요한 오래 도는 프로세스(개발 서버, flutter run)를 러너가 띄우고, 끝나면 러너가 띄운 것만 끈다.
#
# 기본은 사용자가 자기 터미널에서 띄운다. 사용자가 실행 요청 질문에서 "러너가 띄워라"를 고른 대상만 러너가 이 스크립트로 띄운다(references/launch-request.md 6절).
# 이름으로 끄면(pkill node 같은) 사용자가 띄운 서버까지 끈다. 그래서 띄울 때 프로세스 그룹을 기록하고, 끌 때는 그 그룹만 끈다.
# 개발 서버는 보통 자식 프로세스(pnpm → next → node)를 만들므로 PID 하나가 아니라 그룹 전체를 끈다.
#
# 사용: launch.sh start <이름> <작업 디렉터리> [--port <포트>] -- <명령 문자열>
#       launch.sh wait <이름> <정규식> <초>     → 로그에 정규식이 나오거나 프로세스가 끝날 때까지 기다린다
#       launch.sh stop <이름> | --all
#       launch.sh list
#       launch.sh log <이름> [줄 수]
# 상태 디렉터리: IMPL_CHECK_PROCS. 없으면 ${TMPDIR:-/tmp}/impl-check/procs.
#               <이름>.pid(PID 와 PGID), <이름>.log(출력), <이름>.cmd(실행한 명령과 위치)를 둔다.
#               stop 은 .pid 만 지운다. 로그는 검증 증거라서 남긴다.
# 종료 코드: 0 = 성공, 1 = 실패(이미 떠 있음, 포트 사용 중, 패턴 없이 끝남 등), 2 = 사용법 오류
set -uo pipefail

state_dir="${IMPL_CHECK_PROCS:-${TMPDIR:-/tmp}/impl-check/procs}"
state_dir="${state_dir%/}"

usage() {
  sed -n '8,12p' "$0" >&2
  exit 2
}

pid_alive() {
  kill -0 "$1" 2>/dev/null
}

group_alive() {
  kill -0 -- "-$1" 2>/dev/null
}

# PID 와 그 자손을 모두 출력한다. 프로세스 그룹을 따로 만들지 못했을 때(아래 cmd_start) 끌 대상을 정한다.
tree_pids() {
  local p="$1" c
  echo "$p"
  for c in $(pgrep -P "$p" 2>/dev/null); do tree_pids "$c"; done
}

# 기록대로 아직 살아 있는가. 그룹이 있으면 그룹을, 그룹이 "-" 이면 주어진 PID 목록을 본다.
targets_alive() {
  local pgid="$1"
  shift
  if [ "$pgid" != "-" ]; then
    group_alive "$pgid"
    return
  fi
  local p
  for p in "$@"; do pid_alive "$p" && return 0; done
  return 1
}

port_listener() {
  lsof -nP -iTCP:"$1" -sTCP:LISTEN -t 2>/dev/null | head -1
}

cmd_start() {
  [ $# -ge 4 ] || usage
  local name="$1" dir="$2" port=""
  shift 2
  if [ "${1:-}" = "--port" ]; then
    port="${2:-}"
    [ -n "$port" ] || usage
    shift 2
  fi
  [ "${1:-}" = "--" ] || usage
  shift
  local command="$*"
  [ -n "$command" ] || usage
  [ -d "$dir" ] || { echo "error=no-dir dir=$dir"; exit 1; }

  mkdir -p "$state_dir"
  local pid_file="$state_dir/$name.pid" log_file="$state_dir/$name.log"
  if [ -f "$pid_file" ]; then
    local old_pgid
    old_pgid="$(awk '{print $2}' "$pid_file")"
    if [ -n "$old_pgid" ] && targets_alive "$old_pgid" "$(awk '{print $1}' "$pid_file")"; then
      echo "error=already-running name=$name pgid=$old_pgid"
      exit 1
    fi
    rm -f "$pid_file"
  fi
  # 포트를 이미 누가 쓰면 띄우지 않는다. 사용자의 서버일 수 있고, 같은 포트로 띄우면 실패하거나 엉뚱한 서버를 검증한다.
  if [ -n "$port" ]; then
    local holder
    holder="$(port_listener "$port")"
    if [ -n "$holder" ]; then
      echo "error=port-in-use port=$port pid=$holder"
      exit 1
    fi
  fi

  printf 'dir=%s\nport=%s\ncommand=%s\nstarted=%s\n' "$dir" "$port" "$command" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >"$state_dir/$name.cmd"
  # set -m 은 백그라운드 작업마다 새 프로세스 그룹을 만든다. 그래야 stop 이 그룹 단위로 끌 수 있다.
  # nohup 과 stdin 닫기는 Bash 도구의 셸이 끝난 뒤에도 프로세스가 살아 있고, 입력을 기다리며 멈추지 않게 한다.
  # PYTHONUNBUFFERED: 출력이 파일로 가면 Python 은 stdout 을 블록 단위로 모아 쓴다. 그러면 준비 줄이 로그에 늦게 나타나
  # wait 가 timeout 난다(실측: python3 -m http.server 의 "Serving HTTP" 가 10초 동안 로그에 없었다). 다른 명령에는 영향이 없다.
  set -m
  (cd "$dir" && export PYTHONUNBUFFERED=1 && exec nohup bash -c "$command") >"$log_file" 2>&1 </dev/null &
  local pid=$!
  set +m
  disown "$pid" 2>/dev/null || true
  local pgid
  pgid="$(ps -o pgid= -p "$pid" 2>/dev/null | tr -d ' ')"
  # set -m 이 새 그룹을 만들면 자식이 그룹의 우두머리라 pgid 가 pid 와 같다. 샌드박스에서 setpgid 가 막히면
  # (실측: 러너의 셸에서 "setpgid … Operation not permitted") 자식은 이 스크립트를 부른 셸의 그룹에 남는다.
  # 그 그룹 번호로 끄면 같은 그룹의 다른 프로세스까지 끈다. 그래서 그룹 대신 "-" 를 기록하고, stop 은 기록한 PID 와 자손만 끈다.
  if [ "$pgid" != "$pid" ]; then
    echo "warning=no-own-process-group name=$name pid=$pid. stop 은 이 PID 와 자손만 끈다"
    pgid="-"
  fi
  echo "$pid $pgid" >"$pid_file"
  sleep 1
  if ! pid_alive "$pid"; then
    rm -f "$pid_file"
    echo "error=exited-early name=$name log=$log_file"
    tail -n 20 "$log_file"
    exit 1
  fi
  echo "started name=$name pid=$pid pgid=$pgid log=$log_file"
}

cmd_wait() {
  [ $# -eq 3 ] || usage
  local name="$1" pattern="$2" seconds="$3"
  case "$seconds" in '' | *[!0-9]*) usage ;; esac
  local pid_file="$state_dir/$name.pid" log_file="$state_dir/$name.log"
  [ -f "$pid_file" ] || { echo "error=not-started name=$name"; exit 1; }
  local pid
  pid="$(awk '{print $1}' "$pid_file")"
  local deadline=$((SECONDS + seconds))
  while :; do
    if grep -E -m 1 -- "$pattern" "$log_file" 2>/dev/null; then
      echo "matched name=$name"
      return 0
    fi
    if ! pid_alive "$pid"; then
      echo "error=exited name=$name log=$log_file"
      tail -n 30 "$log_file"
      exit 1
    fi
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "error=timeout name=$name seconds=$seconds log=$log_file"
      tail -n 30 "$log_file"
      exit 1
    fi
    sleep 2
  done
}

stop_one() {
  local name="$1"
  local pid_file="$state_dir/$name.pid"
  [ -f "$pid_file" ] || { echo "error=not-started name=$name"; return 1; }
  local pid pgid port
  read -r pid pgid <"$pid_file"
  port="$(sed -n 's/^port=//p' "$state_dir/$name.cmd" 2>/dev/null)"
  # 그룹이 없으면 끄기 전에 자손 목록을 한 번 정해 둔다. 부모가 먼저 끝나면 자손이 init 으로 옮겨 가 나중에는 찾을 수 없다.
  # macOS 기본 bash 3.2 는 set -u 에서 빈 배열을 펼치면 unbound variable 로 멈춘다(실측). 그래서 ${targets[@]+…} 로 펼친다.
  local targets=()
  if [ "$pgid" = "-" ]; then
    # shellcheck disable=SC2207
    targets=($(tree_pids "$pid"))
  fi
  send() {
    if [ "$pgid" = "-" ]; then kill "-$1" ${targets[@]+"${targets[@]}"} 2>/dev/null; else kill "-$1" -- "-$pgid" 2>/dev/null; fi
  }
  if targets_alive "$pgid" ${targets[@]+"${targets[@]}"}; then
    send TERM
    local i
    for i in $(seq 1 20); do
      targets_alive "$pgid" ${targets[@]+"${targets[@]}"} || break
      sleep 0.5
    done
    if targets_alive "$pgid" ${targets[@]+"${targets[@]}"}; then
      send KILL
      sleep 0.5
    fi
  fi
  rm -f "$pid_file"
  # 그룹을 떠난 자식(직접 setsid 한 프로세스)이 포트를 계속 쥐고 있을 수 있다. 사용자의 것일 수도 있어 끄지 않고 알린다.
  local left=""
  if [ -n "$port" ]; then
    left="$(port_listener "$port")"
  fi
  if targets_alive "$pgid" ${targets[@]+"${targets[@]}"}; then
    echo "stopped name=$name result=still-alive pid=$pid pgid=$pgid"
    return 1
  fi
  if [ -n "$left" ]; then
    echo "stopped name=$name result=port-still-open port=$port pid=$left"
    return 1
  fi
  echo "stopped name=$name result=ok"
}

cmd_stop() {
  [ $# -eq 1 ] || usage
  if [ "$1" = "--all" ]; then
    local f status=0 found=0
    for f in "$state_dir"/*.pid; do
      [ -e "$f" ] || continue
      found=1
      stop_one "$(basename "$f" .pid)" || status=1
    done
    [ "$found" -eq 1 ] || echo "stopped result=nothing-running"
    exit "$status"
  fi
  stop_one "$1"
}

cmd_list() {
  local f
  for f in "$state_dir"/*.pid; do
    [ -e "$f" ] || continue
    local name pid pgid
    name="$(basename "$f" .pid)"
    read -r pid pgid <"$f"
    if targets_alive "$pgid" "$pid"; then
      echo "name=$name pid=$pid pgid=$pgid state=running log=$state_dir/$name.log"
    else
      echo "name=$name pid=$pid pgid=$pgid state=exited log=$state_dir/$name.log"
    fi
  done
}

cmd_log() {
  [ $# -ge 1 ] || usage
  tail -n "${2:-50}" "$state_dir/$1.log"
}

[ $# -ge 1 ] || usage
sub="$1"
shift
case "$sub" in
  start) cmd_start "$@" ;;
  wait) cmd_wait "$@" ;;
  stop) cmd_stop "$@" ;;
  list) cmd_list ;;
  log) cmd_log "$@" ;;
  *) usage ;;
esac
