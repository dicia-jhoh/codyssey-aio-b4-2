#!/usr/bin/env bash
# summarize.sh — run_case.sh 가 남긴 *.summary 를 Before/After 비교 표(마크다운)로 모은다.
#
#   사용법: summarize.sh <summary 파일 ...>
#   출력:   | 실행 | 환경 변수 | 결과 | 앱이 일한 시간(초) | 관측 시간(초) |
#
# '앱이 일한 시간' = 앱 출력의 첫 시각 ~ 마지막 시각(죽었으면 곧 생존 시간).
# '관측 시간'      = run_case.sh 가 지켜본 벽시계 시간(살아 있으면 최대 초에서 끊김).

set -uo pipefail

if [ $# -eq 0 ]; then
    echo "사용법: $0 <summary 파일 ...>" >&2
    exit 2
fi

echo "| 실행 | 환경 변수 | 결과 | 앱이 일한 시간(초) | 관측 시간(초) |"
echo "|---|---|---|---:|---:|"
for f in "$@"; do
    if [ ! -r "$f" ]; then
        echo "[ERROR] 읽을 수 없다: $f" >&2
        exit 1
    fi
    awk -F= '
        { k = $1; sub(/^[^=]*=/, ""); v[k] = $0 }
        END {
            # 중간에 끊긴 실행은 요약이 반쪽일 수 있다 → DIED/ALIVE 가 아니면 성공으로 치지 않는다
            if (v["result"] == "DIED") res = "💥 DIED(종료)"
            else if (v["result"] == "ALIVE") res = "✅ ALIVE(생존)"
            else res = "❓ UNKNOWN(요약 불완전)"
            printf "| %s | `%s` | %s | %s | %s |\n", v["name"], v["env"], res, v["app_log_span_seconds"], v["wall_seconds"]
        }' "$f"
done
