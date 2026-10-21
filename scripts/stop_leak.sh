#!/usr/bin/env bash
# stop_leak.sh — 떠 있는 agent-app-leak / agent-app 을 끈다.
#   1) SIGINT(= Ctrl+C) → 5초 기다림
#   2) 아직 살아 있으면 SIGTERM → 5초
#   3) 그래도 살아 있으면 SIGKILL(무조건 종료)
# 어떤 신호에서 꺼졌는지를 출력한다 — 데드락 상태의 앱이 어디까지 반응하는지가 곧 증거다.

set -uo pipefail

pids() { pgrep -u agent-admin -x 'agent-app-leak|agent-app'; }

wait_gone() {
    local i
    for i in $(seq 1 20); do
        [ -z "$(pids)" ] && return 0
        sleep 0.25
    done
    return 1
}

if [ -z "$(pids)" ]; then
    echo "실행 중인 agent-app(-leak) 없음"
    exit 0
fi

for sig in INT TERM KILL; do
    targets=$(pids | tr '\n' ' ')
    [ -z "$targets" ] && break
    echo "[$(date '+%H:%M:%S')] SIG$sig → $targets"
    # shellcheck disable=SC2086  # PID 여러 개를 한 번에 넘긴다
    kill -s "$sig" $targets 2>/dev/null
    if wait_gone; then
        echo "[$(date '+%H:%M:%S')] SIG$sig 로 종료됨"
        exit 0
    fi
    echo "[$(date '+%H:%M:%S')] SIG$sig 후에도 살아 있음"
done
[ -z "$(pids)" ] || { echo "[ERROR] SIGKILL 후에도 남아 있다: $(pids | tr '\n' ' ')" >&2; exit 1; }
