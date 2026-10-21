#!/usr/bin/env bash
# monitor.sh (B4-2 판) — agent-app-leak 상태 점검 + 시스템·프로세스 자원 수집 + monitor.log 기록
#
#   B4-1 의 monitor.sh 와 같고, 장애 분석을 위해 '대상 프로세스 하나'의 수치를 더 잰다.
#     P_CPU  : 그 프로세스가 측정 구간 동안 쓴 CPU(%, 코어 1개 = 100%)  ← /proc/<PID>/stat
#     RSS    : 실제로 차지한 물리 메모리(MB)                           ← /proc/<PID>/status VmRSS
#     P_MEM  : RSS / 전체 메모리(%)
#     THREADS: 스레드 수 · STATE: R(실행)/S(대기)/D/Z …
#   시스템 전체 MEM% 는 큰 서버에서 수백 MB 누수가 1% 도 안 움직이므로, 누수는 RSS 로 본다.
#
#   설치 위치 : $AGENT_HOME/bin/monitor.sh  (agent-dev:agent-core, 750)
#   실행      : agent-admin 의 crontab 이 매분 실행 (* * * * *)
#   종료 코드 : 0 = 정상(경고가 있어도 0) · 1 = Health Check 실패(프로세스 또는 포트)
#
# 값은 전부 환경 변수로 덮어쓸 수 있다(기본값 = 과제 요구값). 시험·다른 앱 관제용.
#   APP_PROC           관제할 프로세스 이름          (기본 agent-app-leak)
#   AGENT_PORT         LISTEN 을 확인할 TCP 포트      (기본 15034)
#   AGENT_LOG_DIR      로그 디렉터리                  (기본 /var/log/agent-app)
#   MONITOR_LOG        로그 파일                      (기본 $AGENT_LOG_DIR/monitor.log)
#   MONITOR_MAX_BYTES  회전 기준 크기                 (기본 10485760 = 10MB)
#   MONITOR_MAX_FILES  보관 파일 수(현재 파일 포함)   (기본 10)
#   WARN_CPU / WARN_MEM / WARN_DISK  경고 임계값 %    (기본 20 / 10 / 80)
#   CPU_SAMPLE_SEC     CPU 사용률 측정 간격(초)       (기본 1)
#   UFW_CONF           sudo 불가 시 참고할 ufw 설정   (기본 /etc/ufw/ufw.conf)
#
# monitor.log 한 줄 형식:  [YYYY-MM-DD HH:MM:SS] PID:n CPU:x% MEM:y% DISK_USED:z% \
#                          PROC:이름 P_CPU:a% RSS:bMB P_MEM:c% THREADS:t STATE:s
# 경고가 있으면 그 아래에 [YYYY-MM-DD HH:MM:SS] WARNING: … 줄을 함께 남긴다(cron 은 화면 출력을 버리므로).

set -uo pipefail
export LC_ALL=C   # 소수점·날짜 형식을 로캘과 무관하게 고정

# cron 은 로그인 셸이 아니라 /etc/profile.d 를 읽지 않는다 → 직접 읽는다
if [ -z "${AGENT_HOME:-}" ] && [ -r /etc/profile.d/agent-app.sh ]; then
    # shellcheck disable=SC1091
    . /etc/profile.d/agent-app.sh
fi

APP_PROC="${APP_PROC:-agent-app-leak}"
AGENT_PORT="${AGENT_PORT:-15034}"
AGENT_LOG_DIR="${AGENT_LOG_DIR:-/var/log/agent-app}"
MONITOR_LOG="${MONITOR_LOG:-$AGENT_LOG_DIR/monitor.log}"
MONITOR_MAX_BYTES="${MONITOR_MAX_BYTES:-10485760}"
MONITOR_MAX_FILES="${MONITOR_MAX_FILES:-10}"
WARN_CPU="${WARN_CPU:-20}"
WARN_MEM="${WARN_MEM:-10}"
WARN_DISK="${WARN_DISK:-80}"
CPU_SAMPLE_SEC="${CPU_SAMPLE_SEC:-1}"
UFW_CONF="${UFW_CONF:-/etc/ufw/ufw.conf}"

now() { date '+%Y-%m-%d %H:%M:%S'; }

# ---------------------------------------------------------------- Health Check

# 앱 PID 하나를 고른다. PyInstaller 로 묶인 앱은 '압축 풀기용 부모 + 실제 파이썬 자식' 두 개가
# 같은 이름으로 뜬다 → 부모도 같은 이름인 자식(실제 일을 하는 쪽)을 고른다. 좀비(Z)는 뺀다.
find_app_pid() {
    ps -C "$APP_PROC" -o pid=,ppid=,stat= 2>/dev/null | awk '
        $3 !~ /^Z/ { pid[NR] = $1; ppid[NR] = $2; alive[$1] = 1; n = NR }
        END {
            for (i = 1; i <= n; i++) if (i in pid && (ppid[i] in alive)) { print pid[i]; exit }
            for (i = 1; i <= n; i++) if (i in pid) { print pid[i]; exit }
        }'
}

port_listening() {
    # -H: 머리줄 없이 → LISTEN 소켓이 하나라도 있으면 출력이 생긴다
    [ -n "$(ss -ltnH "sport = :$AGENT_PORT" 2>/dev/null)" ]
}

# 그 포트를 쥔 프로세스 PID 들. 같은 계정(또는 권한 있는 root)일 때만 보이고, 안 보이면 빈 값
port_owner_pids() {
    ss -ltnpH "sport = :$AGENT_PORT" 2>/dev/null | grep -oE 'pid=[0-9]+' | cut -d= -f2 | sort -u
}

# 포트 주인이 보이는데 그중 관제 대상 앱(같은 이름의 프로세스)이 아닌 것이 있으면 → 다른 프로그램이 포트를 쥔 것
port_owned_by_other() {
    local owners app o
    owners=$(port_owner_pids)
    [ -z "$owners" ] && return 1          # 주인을 볼 수 없으면 LISTEN 만으로 판단
    app=" $(ps -C "$APP_PROC" -o pid= 2>/dev/null | tr -s ' \n' ' ') "
    # 주인이 여럿(SO_REUSEPORT 등)이면 전부 앱이어야 한다 — 하나라도 남이면 그 PID 를 보고
    OTHER_OWNERS=""
    for o in $owners; do
        [[ "$app" == *" $o "* ]] || OTHER_OWNERS+="$o "
    done
    [ -n "$OTHER_OWNERS" ]
}

# -------------------------------------------------------------- Security Check

# 결과: "active" | "inactive" | "unknown" + 근거(어떻게 알았나)
firewall_state() {
    local out
    if command -v ufw >/dev/null 2>&1 || [ -x /usr/sbin/ufw ]; then
        # ufw status 는 root 권한이 필요하다 → sudoers 에 'ufw status' 한 줄만 허용해 둔다
        if out=$(sudo -n ufw status 2>/dev/null); then
            case "$out" in
                *"Status: active"*) echo "active ufw" ;;
                *) echo "inactive ufw" ;;
            esac
            return
        fi
        # sudo 가 막혀 있으면 지금 켜져 있는지 알 수 없다. ufw.conf 의 ENABLED 는 '부팅 때 켤지'일 뿐
        # 지금 상태가 아니다(실측: 컨테이너 재시작 뒤 ENABLED=yes 인데 inactive). 어느 값이든 unknown.
        echo "unknown ufw.conf"
        return
    fi
    if command -v firewall-cmd >/dev/null 2>&1; then
        if [ "$(firewall-cmd --state 2>/dev/null)" = "running" ]; then
            echo "active firewalld"
        else
            echo "inactive firewalld"
        fi
        return
    fi
    echo "unknown none"
}

# ------------------------------------------------------------------ Resources

# 시스템 CPU 와 대상 프로세스 CPU 를 '같은 구간'에서 잰다(두 번 읽은 차이).
#   시스템: (1 - 쉰 시간 / 전체 시간) × 100            ← /proc/stat 첫 줄
#   프로세스: (utime+stime 증가 틱 / 초당 틱) / 경과 초 × 100  ← /proc/<PID>/stat 14·15번째 칸
# 결과: "시스템% 프로세스%"
proc_ticks() {
    # comm(2번째 칸)에 공백이 있을 수 있어 마지막 ')' 뒤부터 센다
    local stat
    stat=$(cat "/proc/$1/stat" 2>/dev/null) || { echo 0; return; }
    stat=${stat##*) }
    awk '{ print $12 + $13 }' <<< "$stat"
}
cpu_sample() {
    local pid="$1" a b pa pb ua ub hz
    hz=$(getconf CLK_TCK)
    a=$(awk '/^cpu /{print $2+$3+$4+$5+$6+$7+$8+$9, $5+$6}' /proc/stat)
    pa=$(proc_ticks "$pid"); ua=$(cut -d' ' -f1 /proc/uptime)
    sleep "$CPU_SAMPLE_SEC"
    b=$(awk '/^cpu /{print $2+$3+$4+$5+$6+$7+$8+$9, $5+$6}' /proc/stat)
    pb=$(proc_ticks "$pid"); ub=$(cut -d' ' -f1 /proc/uptime)
    awk -v a="$a" -v b="$b" -v pa="$pa" -v pb="$pb" -v ua="$ua" -v ub="$ub" -v hz="$hz" 'BEGIN {
        split(a, x, " "); split(b, y, " ")
        total = y[1] - x[1]; idle = y[2] - x[2]; dt = ub - ua
        sys = (total > 0) ? (1 - idle / total) * 100 : 0
        p = (dt > 0 && pb >= pa) ? (pb - pa) / hz / dt * 100 : 0
        printf "%.1f %.1f", sys, p
    }'
}

# 대상 프로세스의 물리 메모리·스레드·상태 → "RSS(MB) P_MEM(%) THREADS STATE"
proc_mem() {
    awk -v total="$(awk '/^MemTotal:/{print $2}' /proc/meminfo)" '
        /^VmRSS:/ { rss = $2 } /^Threads:/ { th = $2 } /^State:/ { st = $2 }
        END { printf "%.1f %.2f %d %s", rss / 1024, (total > 0) ? rss / total * 100 : 0, th, (st == "" ? "?" : st) }
    ' "/proc/$1/status" 2>/dev/null || echo "0.0 0.00 0 ?"
}

# 메모리 사용률 = (전체 - 지금 바로 쓸 수 있는 양) / 전체 × 100  (캐시는 '쓸 수 있는 양'에 포함)
mem_usage() {
    awk '/^MemTotal:/{t=$2} /^MemAvailable:/{a=$2}
         END { printf "%.1f", (t > 0) ? (t - a) / t * 100 : 0 }' /proc/meminfo
}

# 루트(/) 파티션 Used% — df -P 는 한 파일시스템을 한 줄로 찍는다(긴 장치 이름도 안 접힘)
disk_usage() {
    df -P / | awk 'NR == 2 { sub(/%/, "", $5); print $5 }'
}

# a > b (소수 비교는 bash 정수 연산으로 안 되므로 awk 로)
gt() { awk -v a="$1" -v b="$2" 'BEGIN { exit !(a > b) }'; }

# -------------------------------------------------------------------- Logging

# 크기 회전: monitor.log ≥ MAX_BYTES 이면 .1 로 밀고, 가장 오래된 것부터 버려 총 MAX_FILES 개 유지
#   monitor.log → .1 → .2 → … → .(MAX_FILES-1) → 삭제
rotate_log() {
    local size i
    [ -f "$MONITOR_LOG" ] || return 0
    size=$(stat -c %s "$MONITOR_LOG")
    [ "$size" -ge "$MONITOR_MAX_BYTES" ] || return 0
    if [ "$MONITOR_MAX_FILES" -le 1 ]; then   # 1개만 보관 = 새로 시작(예전 설정이 남긴 .1 .2 … 도 지운다)
        local old
        for old in "$MONITOR_LOG".[0-9]*; do
            [[ "$old" =~ \.[0-9]+$ ]] && rm -f -- "$old"
        done
        : > "$MONITOR_LOG"
        echo "[INFO] Log truncated: $MONITOR_LOG (size ${size}B >= ${MONITOR_MAX_BYTES}B)"
        return 0
    fi
    rm -f "$MONITOR_LOG.$((MONITOR_MAX_FILES - 1))"
    for ((i = MONITOR_MAX_FILES - 2; i >= 1; i--)); do
        [ -f "$MONITOR_LOG.$i" ] && mv -f "$MONITOR_LOG.$i" "$MONITOR_LOG.$((i + 1))"
    done
    mv -f "$MONITOR_LOG" "$MONITOR_LOG.1"
    echo "[INFO] Log rotated: $MONITOR_LOG.1 (size ${size}B >= ${MONITOR_MAX_BYTES}B)"
}

# 회전 + 한 줄 추가를 잠금 안에서 한다 — cron(매분)과 수동 실행이 겹쳐도 파일이 꼬이지 않게
append_log() {
    local line="$1"
    (
        flock -w 5 9 || { echo "[WARNING] 로그 잠금 대기 시간 초과" >&2; exit 1; }
        rotate_log
        printf '%s\n' "$line" >> "$MONITOR_LOG"
    ) 9>> "$MONITOR_LOG.lock"
}

fail() {
    echo "[ERROR] $1"
    append_log "[$(now)] ERROR: $1" >/dev/null 2>&1 || true
    exit 1
}

# ======================================================================= main

if [ "$MONITOR_MAX_FILES" -lt 1 ] 2>/dev/null; then MONITOR_MAX_FILES=1; fi
mkdir -p "$(dirname "$MONITOR_LOG")" 2>/dev/null || true

echo "====== SYSTEM MONITOR RESULT ======"
echo
echo "[HEALTH CHECK]"
PID=$(find_app_pid)
printf "Checking process '%s'... " "$APP_PROC"
if [ -z "$PID" ]; then
    echo "[FAIL]"
    fail "process '$APP_PROC' is not running"
fi
echo "[OK] (PID: $PID)"

printf 'Checking port %s... ' "$AGENT_PORT"
if ! port_listening; then
    echo "[FAIL]"
    fail "port $AGENT_PORT is not in LISTEN state"
fi
OTHER_OWNERS=""
if port_owned_by_other; then
    echo "[FAIL]"
    fail "port $AGENT_PORT is held by another process (pid ${OTHER_OWNERS% }), not '$APP_PROC'"
fi
echo "[OK]"

echo
echo "[SECURITY CHECK]"
read -r FW_STATE FW_SRC <<< "$(firewall_state)"
printf 'Checking firewall (%s)... ' "$FW_SRC"
WARNINGS=()
if [ "$FW_STATE" = "active" ]; then
    echo "[OK] active"
elif [ "$FW_STATE" = "unknown" ]; then
    echo "[UNKNOWN]"
    WARNINGS+=("[WARNING] Firewall state unknown (checked via: $FW_SRC — runtime status not readable)")
else
    echo "[$FW_STATE]"
    WARNINGS+=("[WARNING] Firewall is not active ($FW_SRC: $FW_STATE)")
fi

echo
echo "[RESOURCE MONITORING]"
read -r CPU P_CPU <<< "$(cpu_sample "$PID")"
MEM=$(mem_usage)
DISK=$(disk_usage)
read -r RSS P_MEM THREADS STATE <<< "$(proc_mem "$PID")"
echo "CPU Usage : ${CPU}%"
echo "MEM Usage : ${MEM}%"
echo "DISK Used : ${DISK}%"
echo
echo "[PROCESS MONITORING] $APP_PROC (PID $PID)"
echo "P_CPU     : ${P_CPU}%   (코어 1개 = 100%)"
echo "RSS       : ${RSS}MB (${P_MEM}% of RAM)"
echo "THREADS   : ${THREADS}   STATE: ${STATE}"

gt "$CPU" "$WARN_CPU" && WARNINGS+=("[WARNING] CPU threshold exceeded (${CPU}% > ${WARN_CPU}%)")
gt "$MEM" "$WARN_MEM" && WARNINGS+=("[WARNING] MEM threshold exceeded (${MEM}% > ${WARN_MEM}%)")
gt "$DISK" "$WARN_DISK" && WARNINGS+=("[WARNING] DISK threshold exceeded (${DISK}% > ${WARN_DISK}%)")

if [ "${#WARNINGS[@]}" -gt 0 ]; then
    echo
    printf '%s\n' "${WARNINGS[@]}"
fi

TS=$(now)
RECORD="[$TS] PID:$PID CPU:${CPU}% MEM:${MEM}% DISK_USED:${DISK}%"
RECORD+=" PROC:$APP_PROC P_CPU:${P_CPU}% RSS:${RSS}MB P_MEM:${P_MEM}% THREADS:${THREADS} STATE:${STATE}"
for w in "${WARNINGS[@]}"; do
    RECORD+=$'\n'"[$TS] WARNING: ${w#\[WARNING\] }"
done
append_log "$RECORD" || echo "[WARNING] Log append failed: $MONITOR_LOG"

echo
echo "[INFO] Log appended: $MONITOR_LOG"
exit 0
