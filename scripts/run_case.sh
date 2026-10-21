#!/usr/bin/env bash
# run_case.sh — agent-app-leak 을 정해진 환경 변수로 한 번 실행하고, 끝날 때까지(또는 정한 시간까지) 관측한다.
#
#   사용법(컨테이너 안, root):  run_case.sh <이름> <최대 초> [변수=값 ...]
#     예) run_case.sh oom-before-1 120 MEMORY_LIMIT=128 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false
#
#   남는 파일($OUT_DIR, 기본 /var/log/agent-app/b4-2):
#     <이름>.app.log      앱 화면 출력 전체(가상 터미널로 받아 print 문구도 빠짐없이)
#     <이름>.monitor.log  monitor.sh 를 INTERVAL 초마다 돌린 기록(시스템 + 프로세스 수치)
#     <이름>.ps.log       같은 시각의 ps 한 줄(PID·상태·%CPU·RSS·스레드 수·경과 시간)
#     <이름>.summary      시작·끝 시각, 생존 시간, 결과(DIED / ALIVE)
#
#   KEEP=1 이면 시간이 다 돼도 앱을 끄지 않는다(데드락 상태를 그대로 두고 ps -L·top -H 로 더 볼 때).
#   끌 때는 stop_leak.sh.
#
# 관찰 도구(ps·/proc·monitor.sh)만 쓴다. 바이너리 내부는 보지 않는다.

set -uo pipefail
export LC_ALL=C

NAME="${1:?이름이 필요하다}"
MAX_SEC="${2:?최대 초가 필요하다}"
shift 2
OUT_DIR="${OUT_DIR:-/var/log/agent-app/b4-2}"
INTERVAL="${INTERVAL:-3}"
KEEP="${KEEP:-0}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MONITOR="${MONITOR:-$HERE/../monitor.sh}"
APP=/home/agent-admin/agent-app/agent-app-leak

# 이름·경로는 파일 이름과 셸 인자로 쓰인다 → 안전한 글자만(따옴표·공백·/·.. 금지)
[[ "$NAME" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || { echo "[ERROR] 이름은 영문·숫자·._- 만: $NAME" >&2; exit 2; }
# OUT_DIR 은 root 가 chown·chmod 하므로 /var/log/agent-app/ 아래의 '정규화된' 경로만 받는다
# (`/.`·`//` 같은 표기는 / 로 풀리고, 링크가 섞이면 엉뚱한 곳을 바꾼다)
OUT_BASE=/var/log/agent-app/
if ! [[ "$OUT_DIR" =~ ^/[A-Za-z0-9._/-]+$ ]] || [ "$(realpath -m -- "$OUT_DIR")" != "$OUT_DIR" ] ||
    [[ "$OUT_DIR" != "$OUT_BASE"?* ]]; then
    echo "[ERROR] OUT_DIR 은 ${OUT_BASE} 아래의 정규화된 경로여야 한다: $OUT_DIR" >&2
    exit 2
fi
[[ "$MAX_SEC" =~ ^[1-9][0-9]*$ ]] || { echo "[ERROR] 최대 초는 1 이상의 정수: $MAX_SEC" >&2; exit 2; }
if ! [[ "$INTERVAL" =~ ^[0-9]+([.][0-9]+)?$ ]] || ! awk -v i="$INTERVAL" 'BEGIN { exit !(i >= 1) }'; then
    echo "[ERROR] INTERVAL 은 1 이상의 수(초): $INTERVAL" >&2
    exit 2
fi
for kv in "$@"; do
    [[ "$kv" =~ ^[A-Z_]+=[A-Za-z0-9._-]*$ ]] || { echo "[ERROR] 변수=값 형식이 아니다: $kv" >&2; exit 2; }
done

[ "$(id -u)" -eq 0 ] || { echo "[ERROR] root 로 실행한다(su 로 agent-admin 을 띄우기 때문)" >&2; exit 1; }

# 실험은 한 번에 하나 — 앱·포트가 하나뿐이라 겹치면 서로의 프로세스를 끄고 결과가 섞인다
# 잠금 파일은 root 만 쓰는 /run 에(누구나 쓰는 /run/lock 에 두면 남이 링크를 미리 깔 수 있다)
exec 8> /run/b4-2-run_case.lock
flock -n 8 || { echo "[ERROR] 다른 run_case.sh 가 실행 중이다" >&2; exit 1; }

mkdir -p "$OUT_DIR"
chown agent-admin:agent-core "$OUT_DIR"
chmod 2770 "$OUT_DIR"
# monitor.log.lock 은 지우지 않는다 — 다른 monitor.sh 가 잡고 있을 수 있는 잠금 파일이다
for ext in app.log monitor.log ps.log summary; do rm -f "$OUT_DIR/$NAME.$ext"; done

LOG="$OUT_DIR/$NAME.app.log"
leak_pids() { pgrep -u agent-admin -x agent-app-leak; }
now() { date '+%Y-%m-%d %H:%M:%S'; }
# 경로는 셸 문자열에 끼우지 않고 위치 인자($1 $2 …)로 넘긴다 → 따옴표·특수 문자가 명령이 되지 않는다
run_monitor() {
    # shellcheck disable=SC2016  # $1 $2 $3 는 agent-admin 셸이 펼친다(일부러 작은따옴표)
    su - agent-admin -c 'APP_PROC=agent-app-leak MONITOR_LOG="$1" AGENT_LOG_DIR="$2" "$3"' \
        -- run_case "$OUT_DIR/$NAME.monitor.log" "$OUT_DIR" "$MONITOR" > /dev/null 2>&1
}

# 앞 실험이 남아 있으면 포트(15034)가 겹친다 → 먼저 끈다
"$HERE/stop_leak.sh" >/dev/null 2>&1

# script(가상 터미널): 출력이 파일이면 파이썬 print 가 버퍼에 갇혀, 강제 종료 직전 문구가 사라진다(실측)
# set -m: 백그라운드여도 SIGINT 를 무시하도록 물려받지 않게
# 변수=값 목록은 위에서 [A-Z_]+=[A-Za-z0-9._-]* 만 통과시켰다
# shellcheck disable=SC2016  # $1 $2 는 agent-admin 셸이 펼친다(일부러 작은따옴표)
su - agent-admin -c "set -m; export AGENT_KEY_PATH=\$AGENT_HOME/api_keys $*; "'script -qfec "$1" "$2" > /dev/null 2>&1 &' \
    -- run_case "$APP" "$LOG"

START_EPOCH=$(date +%s.%N)
START_TS=$(now)
for _ in $(seq 1 40); do
    grep -qE 'Agent READY|Boot Failed' "$LOG" 2>/dev/null && break
    sleep 0.25
done
if ! grep -q 'Agent READY' "$LOG" 2>/dev/null; then
    echo "[ERROR] 부팅 실패 — $LOG" >&2
    tail -n 20 "$LOG" >&2
    "$HERE/stop_leak.sh" >/dev/null 2>&1   # 떠 있는 채 남으면 다음 실험의 포트를 막는다
    exit 1
fi
echo "[$START_TS] START $NAME $* (interval ${INTERVAL}s, max ${MAX_SEC}s)"

RESULT=ALIVE
END_TS=""
while :; do
    elapsed=$(awk -v s="$START_EPOCH" -v n="$(date +%s.%N)" 'BEGIN { printf "%d", n - s }')
    if [ -z "$(leak_pids)" ]; then
        RESULT=DIED
        END_TS=$(now)
        # 죽은 뒤 한 번 더 관제 → monitor.sh 의 Health Check 가 'ERROR: … not running' 을 남긴다
        run_monitor
        break
    fi
    [ "$elapsed" -ge "$MAX_SEC" ] && break
    t0=$(date +%s.%N)
    run_monitor
    pid=$(leak_pids | tail -n 1)
    if [ -n "$pid" ]; then
        printf '[%s] %s\n' "$(now)" \
            "$(ps -o pid=,stat=,%cpu=,rss=,nlwp=,etime= -p "$pid" | awk '{printf "PID:%s STAT:%s %%CPU(누적평균):%s RSS:%.1fMB NLWP:%s ETIME:%s", $1,$2,$3,$4/1024,$5,$6}')" \
            >> "$OUT_DIR/$NAME.ps.log"
    fi
    # 한 바퀴를 INTERVAL 초에 맞춘다(monitor.sh 가 CPU 를 1초 재므로 그만큼 뺀다)
    rest=$(awk -v i="$INTERVAL" -v a="$t0" -v b="$(date +%s.%N)" 'BEGIN { r = i - (b - a); print (r > 0 ? r : 0) }')
    sleep "$rest"
done

# 앱 화면 출력의 첫 시각 ~ 마지막 시각 = 앱이 실제로 일한 시간(감시 주기와 무관하게 정확)
# (가상 터미널 출력은 줄 끝이 CRLF. 파일은 그대로 두고 읽을 때만 \r 을 뗀다 —
#  KEEP=1 로 앱이 아직 쓰는 중일 수 있어, sed -i 로 바꾸면 앱이 지워진 옛 파일에 계속 쓴다)
# 시각을 전부 변수에 담지 않고 첫·끝만 남기며 흘려 읽는다(긴 실행에서도 메모리 일정)
IFS=$'\t' read -r first last < <(tr -d '\r' < "$LOG" | awk '
    match($0, /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] [0-9][0-9]:[0-9][0-9]:[0-9][0-9]/) {
        t = substr($0, 1, RLENGTH); if (!seen++) f = t; l = t
    }
    END { printf "%s\t%s\n", f, l }')
app_span=$(( $(date -d "$last" +%s) - $(date -d "$first" +%s) ))
wall=$(awk -v s="$START_EPOCH" -v n="$(date +%s.%N)" 'BEGIN { printf "%d", n - s }')

{
    echo "name=$NAME"
    echo "env=$*"
    echo "start=$START_TS"
    echo "end=${END_TS:-$(now)}"
    echo "result=$RESULT"
    echo "wall_seconds=$wall"
    echo "app_log_first=$first"
    echo "app_log_last=$last"
    echo "app_log_span_seconds=$app_span"
} > "$OUT_DIR/$NAME.summary"
cat "$OUT_DIR/$NAME.summary"

if [ "$RESULT" = ALIVE ] && [ "$KEEP" != 1 ]; then
    "$HERE/stop_leak.sh"
fi
exit 0
