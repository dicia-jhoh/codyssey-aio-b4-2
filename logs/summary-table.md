| 실행 | 환경 변수 | 결과 | 앱이 일한 시간(초) | 관측 시간(초) |
|---|---|---|---:|---:|
| oom-after-256 | `MEMORY_LIMIT=256 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false` | 💥 DIED(종료) | 32 | 33 |
| oom-after-512 | `MEMORY_LIMIT=512 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false` | ✅ ALIVE(생존) | 149 | 150 |
| oom-before-128-a | `MEMORY_LIMIT=128 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false` | 💥 DIED(종료) | 17 | 18 |
| oom-before-128-b | `MEMORY_LIMIT=128 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false` | 💥 DIED(종료) | 17 | 18 |
| oom-before-200-c | `MEMORY_LIMIT=200 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false` | 💥 DIED(종료) | 23 | 24 |
| cpu-after-30 | `MEMORY_LIMIT=512 CPU_MAX_OCCUPY=30 MULTI_THREAD_ENABLE=false` | ✅ ALIVE(생존) | 148 | 150 |
| cpu-after-50 | `MEMORY_LIMIT=512 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false` | ✅ ALIVE(생존) | 148 | 150 |
| cpu-before-100-a | `MEMORY_LIMIT=512 CPU_MAX_OCCUPY=100 MULTI_THREAD_ENABLE=false` | 💥 DIED(종료) | 27 | 27 |
| cpu-before-100-b | `MEMORY_LIMIT=512 CPU_MAX_OCCUPY=100 MULTI_THREAD_ENABLE=false` | 💥 DIED(종료) | 36 | 39 |
| cpu-before-80-c | `MEMORY_LIMIT=512 CPU_MAX_OCCUPY=80 MULTI_THREAD_ENABLE=false` | 💥 DIED(종료) | 27 | 27 |
| cpu-before-90-top | `MEMORY_LIMIT=512 CPU_MAX_OCCUPY=90 MULTI_THREAD_ENABLE=false` | 💥 DIED(종료) | 30 | 30 |
| deadlock-after-false | `MEMORY_LIMIT=512 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false` | ✅ ALIVE(생존) | 119 | 120 |
| deadlock-before-true-a | `MEMORY_LIMIT=512 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=true` | ✅ ALIVE(생존) | 9 | 27 |
| deadlock-before-true-b | `MEMORY_LIMIT=512 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=true` | ✅ ALIVE(생존) | 9 | 21 |
