#!/usr/bin/env bash
# 10-leak-app.sh — B4-1 에서 만든 컨테이너 위에 B4-2 실습을 준비한다(root 로 1번).
#
#   1) 이 저장소(/opt/b4-2)를 root 소유·읽기 전용으로 정리 — agent-admin 은 읽기·실행만
#   2) B4-1 의 agent-app 이 15034 를 쥐고 있으면 끈다(같은 포트를 쓴다)
#   3) 제공 앱 agent-app-leak 을 $AGENT_HOME 에 agent-admin:agent-core 750 으로 설치
#   4) 실험 기록 폴더 /var/log/agent-app/b4-2 (agent-core 만)

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_SRC="${APP_SRC:-$REPO_DIR/agent-app-leak}"
AGENT_HOME=/home/agent-admin/agent-app
OUT_DIR=/var/log/agent-app/b4-2

[ "$(id -u)" -eq 0 ] || { echo "[ERROR] root 로 실행한다" >&2; exit 1; }
id agent-admin >/dev/null 2>&1 || { echo "[ERROR] agent-admin 이 없다 — B4-1 setup 을 먼저 한다" >&2; exit 1; }
[ -f "$APP_SRC" ] || { echo "[ERROR] 제공 앱이 없다: $APP_SRC (agent-app-leak 을 저장소 폴더에 둔다)" >&2; exit 1; }

echo "==> 저장소 권한 정리: $REPO_DIR (root 소유, 다른 계정은 읽기·실행만)"
chown -R root:root "$REPO_DIR"
chmod -R go-w "$REPO_DIR"
chmod 755 "$REPO_DIR"/monitor.sh "$REPO_DIR"/scripts/*.sh "$REPO_DIR"/setup/*.sh

echo "==> B4-1 agent-app 정리(15034 를 비운다)"
"$REPO_DIR/scripts/stop_leak.sh"

echo "==> agent-app-leak 설치"
install -o agent-admin -g agent-core -m 750 "$APP_SRC" "$AGENT_HOME/agent-app-leak"
ls -l "$AGENT_HOME/agent-app-leak"

echo "==> 실험 기록 폴더 $OUT_DIR"
mkdir -p "$OUT_DIR"
chown agent-admin:agent-core "$OUT_DIR"
chmod 2770 "$OUT_DIR"
ls -ld "$OUT_DIR"
