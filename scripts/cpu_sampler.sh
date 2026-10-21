#!/usr/bin/env bash
# cpu_sampler.sh — 한 프로세스의 CPU 사용률을 아주 짧은 간격으로 잰다.
#
#   사용법: cpu_sampler.sh [간격초=0.1] [프로세스이름=agent-app-leak] [최대초=120]
#   출력:   HH:MM:SS.mmm  구간CPU%   (코어 1개 = 100%)
#
# top·monitor.sh 는 1초 이상을 평균 내므로, 0.1초짜리 짧은 폭주(burst)는 평균에 묻혀 거의 0 으로 보인다.
# /proc/<PID>/stat 의 utime+stime(틱) 증가량을 짧은 간격으로 빼서 그 순간의 사용률을 본다.
# 틱 = 1/CLK_TCK 초(보통 10ms) → 0.1초 간격이면 10% 단위로 보인다.

set -uo pipefail
export LC_ALL=C

STEP="${1:-0.1}"
NAME="${2:-agent-app-leak}"
MAX_SEC="${3:-120}"
HZ=$(getconf CLK_TCK)
# 0 이나 음수 간격이면 쉬지 않고 돌아 코어 하나를 태운다 → 0.01초 이상만
if ! [[ "$STEP" =~ ^[0-9]+([.][0-9]+)?$ ]] || ! awk -v s="$STEP" 'BEGIN { exit !(s >= 0.01) }'; then
    echo "[ERROR] 간격은 0.01 이상의 초: $STEP" >&2
    exit 2
fi
[[ "$MAX_SEC" =~ ^[1-9][0-9]*$ ]] || { echo "[ERROR] 최대 초는 1 이상의 정수: $MAX_SEC" >&2; exit 2; }

# PyInstaller 앱은 부모·자식이 같은 이름 → 부모도 같은 이름인 자식(실제 일하는 쪽). 하나뿐이면 그것.
pick_pid() {
    ps -C "$NAME" -o pid=,ppid=,stat= | awk '
        $3 !~ /^Z/ { pid[NR] = $1; pp[NR] = $2; alive[$1] = 1; n = NR }
        END {
            for (i = 1; i <= n; i++) if (i in pid && (pp[i] in alive)) { print pid[i]; exit }
            for (i = 1; i <= n; i++) if (i in pid) { print pid[i]; exit }
        }'
}

pid=""
for _ in $(seq 1 40); do
    pid=$(pick_pid)
    [ -n "$pid" ] && break
    sleep 0.25
done
[ -n "$pid" ] || { echo "[ERROR] '$NAME' 프로세스가 없다" >&2; exit 1; }
echo "# pid=$pid step=${STEP}s hz=$HZ"

ticks() { local s; s=$(cat "/proc/$pid/stat" 2>/dev/null) || return 1; s=${s##*) }; awk '{ print $12 + $13 }' <<< "$s"; }
uptime_s() { cut -d' ' -f1 /proc/uptime; }

prev=$(ticks) || exit 0
pt=$(uptime_s)
end=$(awk -v t="$pt" -v m="$MAX_SEC" 'BEGIN { print t + m }')
while :; do
    sleep "$STEP"
    cur=$(ticks) || break        # 프로세스가 끝났다
    ct=$(uptime_s)
    awk -v a="$prev" -v b="$cur" -v t0="$pt" -v t1="$ct" -v hz="$HZ" -v ts="$(date +%H:%M:%S.%3N)" \
        'BEGIN { dt = t1 - t0; printf "%s %6.1f%%\n", ts, (dt > 0) ? (b - a) / hz / dt * 100 : 0 }'
    prev=$cur
    pt=$ct
    awk -v t="$ct" -v e="$end" 'BEGIN { exit !(t >= e) }' && break
done
echo "# end (process gone or max ${MAX_SEC}s)"
