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

[ "$(id -u)" -eq 0 ] || { echo "[ERROR] root 로 실행한다(su 로 agent-admin 을 띄우기 때문)" >&2; exit 1; }
[[ "$MAX_SEC" =~ ^[0-9]+$ ]] || { echo "[ERROR] 최대 초는 정수: $MAX_SEC" >&2; exit 2; }
for kv in "$@"; do
    [[ "$kv" =~ ^[A-Z_]+=[A-Za-z0-9._-]*$ ]] || { echo "[ERROR] 변수=값 형식이 아니다: $kv" >&2; exit 2; }
done

mkdir -p "$OUT_DIR"
chown agent-admin:agent-core "$OUT_DIR"
chmod 2770 "$OUT_DIR"
for ext in app.log monitor.log ps.log summary; do rm -f "$OUT_DIR/$NAME.$ext"; done

leak_pids() { pgrep -u agent-admin -x agent-app-leak; }
now() { date '+%Y-%m-%d %H:%M:%S'; }

# 앞 실험이 남아 있으면 포트(15034)가 겹친다 → 먼저 끈다
"$HERE/stop_leak.sh" >/dev/null 2>&1

# script(가상 터미널): 출력이 파일이면 파이썬 print 가 버퍼에 갇혀, 강제 종료 직전 문구가 사라진다(실측)
# set -m: 백그라운드여도 SIGINT 를 무시하도록 물려받지 않게
su - agent-admin -c "set -m; export AGENT_KEY_PATH=\$AGENT_HOME/api_keys $*; \
    script -qfec '$APP' '$OUT_DIR/$NAME.app.log' > /dev/null 2>&1 &"

START_EPOCH=$(date +%s.%N)
START_TS=$(now)
for _ in $(seq 1 40); do
    grep -qE 'Agent READY|Boot Failed' "$OUT_DIR/$NAME.app.log" 2>/dev/null && break
    sleep 0.25
done
if ! grep -q 'Agent READY' "$OUT_DIR/$NAME.app.log" 2>/dev/null; then
    echo "[ERROR] 부팅 실패 — $OUT_DIR/$NAME.app.log" >&2
    tail -n 20 "$OUT_DIR/$NAME.app.log" >&2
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
        su - agent-admin -c "APP_PROC=agent-app-leak MONITOR_LOG='$OUT_DIR/$NAME.monitor.log' \
            AGENT_LOG_DIR='$OUT_DIR' '$MONITOR'" > /dev/null 2>&1
        break
    fi
    [ "$elapsed" -ge "$MAX_SEC" ] && break
    t0=$(date +%s.%N)
    su - agent-admin -c "APP_PROC=agent-app-leak MONITOR_LOG='$OUT_DIR/$NAME.monitor.log' \
        AGENT_LOG_DIR='$OUT_DIR' '$MONITOR'" > /dev/null 2>&1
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

# 가상 터미널 출력은 줄 끝이 CRLF → 읽기 좋게 LF 로
sed -i 's/\r$//' "$OUT_DIR/$NAME.app.log"

# 앱 화면 출력의 첫 시각 ~ 마지막 시각 = 앱이 실제로 일한 시간(감시 주기와 무관하게 정확)
first=$(grep -oE '^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9:]{8}' "$OUT_DIR/$NAME.app.log" | head -n 1)
last=$(grep -oE '^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9:]{8}' "$OUT_DIR/$NAME.app.log" | tail -n 1)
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
