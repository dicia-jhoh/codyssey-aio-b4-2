# [Bug] CPU Latency - CpuWorker 부하가 50% 를 넘는 순간 WATCHDOG 이 SIGTERM 으로 프로세스를 끊는다(CPU_MAX_OCCUPY>50 에서 30초 안팎)

> 라벨: `bug` `cpu` `watchdog` · 환경: Ubuntu 24.04 컨테이너(`b4-ubuntu`), agent-admin 계정, 2026-10-21
> 원본 로그: [`logs/cpu/`](../logs/cpu/)

## 1. Description (현상 설명)

| 육하원칙 | 내용 |
|---|---|
| 누가(무엇이) | `agent-app-leak` (PID 5887, 일반 계정 agent-admin) — 그 안의 `CpuWorker` |
| 언제 | 22:24:07 시작 → **27초 뒤** 22:24:34 종료. 같은 조건 재실행은 36초, CPU_MAX_OCCUPY=80 은 27초 |
| 어디서 | 실습 컨테이너 `b4-ubuntu`, 포트 15034 |
| 무엇을 | `WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM)` 를 찍고 프로세스가 종료됐다 |
| 어떻게 | 앱이 보고하는 CPU 부하(`Current Load`)가 3.1초마다 5% → 8% → 16% → … → 53.5% 로 올라갔다. 50% 를 넘는 첫 측정에서 `CPU Threshold Violated!` → 즉시 SIGTERM. 종료 코드 143 |
| 왜 | `CPU_MAX_OCCUPY=100` 이 앱 권장값(50% 미만)보다 커서 부하가 50% 선을 넘을 수 있었고, 앱의 **과점유 방지 정책(Watchdog)** 이 시스템 보호를 위해 프로세스를 끊었다 |

조건: `MEMORY_LIMIT=512 CPU_MAX_OCCUPY=100 MULTI_THREAD_ENABLE=false`. 시작 화면이 이미 경고했다.

```text
 [ MEMORY ] Limit: 512MB 		[ OK ]
 [ CPU    ] Limit: 100%  		[ WARNING: Recommend Under 50% ]
 [ THREAD ] Concurrency: False 		[ OK ]
```

## 2. Evidence & Logs (증거 자료)

### 2-1. 프로그램 실행 로그 — 부하 상승과 종료
출처는 [`cpu-before-100-a.app.log`](../logs/cpu/cpu-before-100-a.app.log).

```text
2026-10-21 22:24:09,225 [INFO] [CpuWorker] Current Load: 5.00%
2026-10-21 22:24:12,325 [INFO] [CpuWorker] Current Load: 7.98%
2026-10-21 22:24:15,426 [INFO] [CpuWorker] Current Load: 16.39%
2026-10-21 22:24:18,526 [INFO] [CpuWorker] Current Load: 23.89%
2026-10-21 22:24:21,626 [INFO] [CpuWorker] Current Load: 25.30%
2026-10-21 22:24:24,727 [INFO] [CpuWorker] Current Load: 34.06%
2026-10-21 22:24:27,827 [INFO] [CpuWorker] Current Load: 40.52%
2026-10-21 22:24:30,928 [INFO] [CpuWorker] Current Load: 49.32%
2026-10-21 22:24:34,028 [INFO] [CpuWorker] Current Load: 53.54%
2026-10-21 22:24:34,128 [CRITICAL] [CpuWorker] CPU Threshold Violated! (53.540000000000006%).

>>> [SYSTEM] WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM) <<<

Script done on 2026-10-21 22:24:34+09:00 [COMMAND_EXIT_CODE="143"]
```
**오류가 아니라 보호 조치라는 근거.**
- 종료 직전 줄이 예외(Traceback)가 아니라 `[CRITICAL] … Threshold Violated!` + `WATCHDOG: … EMERGENCY ABORT` 다. 정해 둔 규칙에 따른 판정이다.
- 종료 코드 **143 = 128 + 15(SIGTERM)**. 「정상 종료를 요청하는」 신호로 끝났다. 충돌(SIGSEGV=139)이나 강제 종료(SIGKILL=137)가 아니다.
- 네 번 모두 **50% 를 처음 넘은 바로 그 측정**(53.54%, 56.24%, 53.26%, 57.20%)에서 0.1초 안에 끊겼다. 문턱값이 일정하다.

### 2-2. 특정 프로세스만 튄다 — 0.1초 단위 CPU(`cpu_sampler.sh`)
`top`·`monitor.sh` 는 1초 이상을 평균 내므로 이 앱의 짧은 폭주가 평균에 묻힌다. 그래서 `/proc/<PID>/stat` 을 0.1초마다 읽었다.
출처는 [`cpu-before-100-a.sampler.log`](../logs/cpu/cpu-before-100-a.sampler.log) — 240개 샘플 중 0 이 아닌 8개 전부다.

```text
22:24:12.332    9.1%    ← Load 7.98% 직후
22:24:15.450   20.0%    ← Load 16.39%
22:24:18.566   20.0%    ← Load 23.89%
22:24:21.681   20.0%    ← Load 25.30%
22:24:24.796   40.0%    ← Load 34.06%
22:24:27.912   36.4%    ← Load 40.52%
22:24:31.028   50.0%    ← Load 49.32%
22:24:34.040   10.0%    ← Load 53.54% → 0.1초 뒤 WATCHDOG
```

```mermaid
xychart-beta
    title "cpu-before-100-a: 앱 보고 부하(막대) vs 0.1초 실측 CPU(선), %"
    x-axis ["+3s", "+6s", "+9s", "+12s", "+15s", "+18s", "+21s", "+24s"]
    y-axis "%" 0 --> 60
    bar [7.98, 16.39, 23.89, 25.30, 34.06, 40.52, 49.32, 53.54]
    line [9.1, 20.0, 20.0, 20.0, 40.0, 36.4, 50.0, 10.0]
```

- 3.1초마다 **한 번씩, 0.1초 정도** 코어 하나를 세게 쓰고(폭주, burst) 나머지는 쉰다. 폭주 세기가 앱이 보고한 부하를 따라 9% → 50% 로 오른다.
- 같은 시각 `monitor.sh` 의 시스템 CPU 는 9.4~12.1% 로 평탄했다(호스트 16코어). 프로세스 P_CPU 는 1초 창이 폭주를 비켜 가 0.0% 였다.
  출처: [`cpu-before-100-a.monitor.log`](../logs/cpu/cpu-before-100-a.monitor.log). **시스템 전체가 아니라 이 프로세스 하나의 문제**라는 근거다.
- 교훈: 짧게 튀는 부하는 **관측 창이 길면 안 보인다**(평균에 희석). 관제 주기·창 길이를 장애 모양에 맞춰야 한다.

### 2-3. 시스템 도구 — top
`top` 을 0.5초 간격으로 돌려 이 프로세스 줄만 모은 결과다([`cpu-before-90-top.top.log`](../logs/cpu/cpu-before-90-top.top.log)).
0.5초 창에서도 3초마다 한 번 %CPU 가 튀고, 그 크기가 커진다.

```text
시각     PID   USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
22:42:10   23669 agent-a+  30  10   27096  21296  11684 S   2.0   0.0   0:00.05 agent-a+
22:42:13   23669 agent-a+  30  10   27096  21296  11684 S   4.0   0.0   0:00.07 agent-a+
22:42:16   23669 agent-a+  30  10   27096  21296  11684 S   4.0   0.0   0:00.09 agent-a+
22:42:20   23669 agent-a+  30  10   27096  21296  11684 S   4.0   0.0   0:00.11 agent-a+
22:42:23   23669 agent-a+  30  10   27096  21296  11684 S   8.0   0.0   0:00.15 agent-a+
22:42:26   23669 agent-a+  30  10   27096  21296  11684 S   6.0   0.0   0:00.18 agent-a+
22:42:29   23669 agent-a+  30  10   27096  21296  11684 S   8.0   0.0   0:00.22 agent-a+
22:42:32   23669 agent-a+  30  10   27096  21296  11684 S  10.0   0.0   0:00.27 agent-a+
(같은 실행의 앱 로그: Load 11.95% → 18.17% → … → 48.52% → 57.20% → 22:42:35 WATCHDOG SIGTERM)
```

## 3. Root Cause Analysis (원인 분석)

**증거로 본 원인.**
- `CpuWorker` 는 주기마다 일을 조금씩 늘린다. `CPU_MAX_OCCUPY` 가 그 **상한**이다.
  - 상한 ≤ 50 이면 상한에서 `Peak reached → Starting cooldown` 으로 내려온다(After 로그).
  - 상한 > 50(80, 90, 100)이면 50 을 지나 계속 오른다.
- Watchdog 의 문턱은 CPU_MAX_OCCUPY 와 상관없이 **50%** 다. 80·90·100 모두 50 을 넘긴 첫 측정에서 끊겼다. 시작 화면의 `Recommend Under 50%` 와 같은 값이다.
- 즉 원인은 **설정(상한 100) > 보호 정책 문턱(50)** 이다. 버그로 넘어진 게 아니라, 설계된 보호 장치가 설계대로 작동했다.

**관련 OS 동작 원리 — CPU 를 독점하면 왜 시스템이 느려지나.**

```mermaid
sequenceDiagram
    participant S as 스케줄러(CFS/EEVDF)
    participant H as 과점유 프로세스
    participant W as 웹 요청 처리 프로세스
    S->>H: 시간 조각(time slice) 할당
    Note over H: 계산만 계속(놓지 않음)
    W-->>S: 실행 가능(Runnable) — 런큐에서 대기
    S->>H: 또 할당(쉬는 코어가 없으면 W 는 계속 대기)
    S->>W: 겨우 차례 → 응답 지연(Latency) 증가
```

- 코어 하나는 한순간에 한 스레드만 돌린다. 스케줄러가 짧은 **시간 조각**으로 번갈아 돌려 「동시에」처럼 보이게 한다.
- 어떤 프로세스가 CPU 를 오래 쥐면, 실행 준비가 된 다른 프로세스가 **런큐에서 기다리는 시간**이 늘어난다. 사용자는 이를 「느려짐(응답 지연)」으로 느낀다.
  코어 수보다 바쁜 스레드가 많아지면 load average 가 코어 수를 넘고 대기가 급격히 길어진다.
- 그래서 운영체제와 앱은 보호 장치를 둔다.
  - **nice**: 이 앱은 시작하자마자 `Process priority lowered (nice=10)` — 스스로 양보 순위를 낮췄다(`ps` STAT 의 `N`).
  - **cgroup CPU quota**: 쓸 수 있는 CPU 시간 자체를 제한한다.
  - **Watchdog**: 지켜보다가 넘으면 끊는다. 이 앱은 SIGTERM 을 보낸다(「정리하고 끝내라」 — 받는 쪽이 정리할 기회가 있는 신호).

## 4. Workaround & Verification (조치 및 검증)

**조치.** `CPU_MAX_OCCUPY` 를 Watchdog 문턱 이하로 낮췄다. 다른 값(MEMORY_LIMIT=512, MULTI_THREAD_ENABLE=false)은 그대로다.

| 실행 | CPU_MAX_OCCUPY | 결과 | 생존 시간 | 종료 직전 부하 / 최고 부하 |
|---|---:|---|---:|---|
| cpu-before-100-a | 100 | 💥 WATCHDOG SIGTERM | **27초** | 53.54% |
| cpu-before-100-b | 100 | 💥 WATCHDOG SIGTERM | 36초 | 56.24% |
| cpu-before-80-c | 80 | 💥 WATCHDOG SIGTERM | 27초 | 53.26% |
| **cpu-after-50** | **50** | ✅ **150초 관측 내내 생존** | 148초+ | `Peak reached (50.00%)` → cooldown 2회 |
| **cpu-after-30** | **30** | ✅ **150초 관측 내내 생존** | 148초+ | `Peak reached (30.00%)` → cooldown 4회 |
| (참고) cpu-before-90-top | 90 | 💥 WATCHDOG SIGTERM | 30초 | 57.20% — top 캡처용 실행 |

After 의 앱 로그(출처 [`cpu-after-50.app.log`](../logs/cpu/cpu-after-50.app.log), [`cpu-after-30.app.log`](../logs/cpu/cpu-after-30.app.log)):

```text
 [ CPU    ] Limit: 50%  		[ OK ]
2026-10-21 22:26:14,057 [INFO] [CpuWorker] Peak reached (50.00%). Starting cooldown...
2026-10-21 22:26:41,961 [INFO] [CpuWorker] Cooldown complete (5.00%). Resuming load increase...
2026-10-21 22:27:09,865 [INFO] [CpuWorker] Peak reached (50.00%). Starting cooldown...
2026-10-21 22:27:43,970 [INFO] [CpuWorker] Cooldown complete (5.00%). Resuming load increase...

 [ CPU    ] Limit: 30%  		[ OK ]
2026-10-21 22:28:43,633 [INFO] [CpuWorker] Peak reached (30.00%). Starting cooldown...
2026-10-21 22:28:59,135 [INFO] [CpuWorker] Cooldown complete (5.00%). Resuming load increase...
```

설정값별 생존 시간을 그래프로 그리면 이렇다.

```mermaid
xychart-beta
    title "CPU_MAX_OCCUPY 별 생존 시간(초) — 50·30 은 관측 150초 내내 생존"
    x-axis ["100 (a)", "100 (b)", "90", "80", "50", "30"]
    y-axis "생존 시간(초)" 0 --> 160
    bar [27, 36, 30, 27, 148, 148]
```

- 상한을 50 이하로 두면 부하가 상한에서 멈추고 `Cooldown complete (5.00%)` 까지 내려갔다가 다시 오르는 **톱니 모양**이 된다. Watchdog 선을 넘지 않는다.
- 생존 시간 차이: 27~36초 → 150초 관측 끝까지(끝낼 때는 우리가 SIGTERM 으로 끔).

**근본 해결 제안(선택).**
1. 상한 설정값을 검증 단계에서 막기 — 부팅 점검(`[6/6] Verifying Mission Environment`)이 경고만 하지 말고, 문턱보다 큰 상한은 거부하거나 문턱으로 낮춰 시작한다.
2. 무거운 계산은 별도 작업 큐·프로세스로 빼서 요청 처리 스레드와 분리하고, cgroup(`CPUQuota=`)으로 상한을 커널이 강제하게 한다.
3. 관제는 1초 평균만 보지 말고 짧은 창(0.1~0.5초)의 최대값이나 `pidstat -u 1` 류의 프로세스별 지표를 함께 본다(2-2 의 교훈).
