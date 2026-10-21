# [Bug] OOM Crash - 메모리가 3초마다 25MB 씩 늘다가 MEMORY_LIMIT 에 닿는 순간 MemoryGuard 가 프로세스를 스스로 죽인다

> 라벨: `bug` `memory-leak` `OOM` · 환경: Ubuntu 24.04 컨테이너(`b4-ubuntu`), agent-admin 계정, 2026-10-21
> 원본 로그: [`logs/oom/`](../logs/oom/)

## 1. Description (현상 설명)

| 육하원칙 | 내용 |
|---|---|
| 누가(무엇이) | `agent-app-leak` (PID 279, 일반 계정 agent-admin 으로 실행) |
| 언제 | 2026-10-21 22:19:26 시작 → **17초 뒤** 22:19:44 종료 (같은 조건 2회 모두 17초) |
| 어디서 | 실습 컨테이너 `b4-ubuntu`, 포트 15034 |
| 무엇을 | 경고 없이 프로세스가 사라졌다(포트 15034 도 닫힘) |
| 어떻게 | 물리 메모리(RSS)가 3초마다 25MB 씩 일정하게 늘다가, 150MB 에서 `SELF-TERMINATED (Memory Limit Exceeded)` 를 찍고 종료 코드 137(SIGKILL)로 끝났다 |
| 왜 | 앱이 만든 데이터를 돌려주지 않는 **메모리 누수** + `MEMORY_LIMIT=128` 이 앱 권장값(256MB 초과)보다 작아, 앱 내부 보호 정책 **MemoryGuard** 가 한도 초과 시 스스로를 강제 종료 |

조건: `MEMORY_LIMIT=128 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false`. 부팅 6단계는 모두 `[OK]` 였고,
시작 직후 자원 점검 화면이 이미 경고를 띄웠다.

```text
 [ MEMORY ] Limit: 128MB 		[ WARNING: Recommend Over 256MB ]
 [ CPU    ] Limit: 50%  		[ OK ]
 [ THREAD ] Concurrency: False 		[ OK ]
```

## 2. Evidence & Logs (증거 자료)

### 2-1. monitor.sh 관제 로그 — 메모리 상승 수치
3초마다 `monitor.sh`(B4-2 판: 대상 프로세스의 RSS 까지 기록)를 돌린 결과다. 출처는 [`oom-before-128-a.monitor.log`](../logs/oom/oom-before-128-a.monitor.log).

```text
[2026-10-21 22:19:28] PID:279 … PROC:agent-app-leak P_CPU:0.0% RSS:20.8MB  P_MEM:0.03% THREADS:1 STATE:S
[2026-10-21 22:19:31] PID:279 … PROC:agent-app-leak P_CPU:0.0% RSS:45.8MB  P_MEM:0.07% THREADS:1 STATE:S
[2026-10-21 22:19:34] PID:279 … PROC:agent-app-leak P_CPU:0.0% RSS:70.8MB  P_MEM:0.11% THREADS:1 STATE:S
[2026-10-21 22:19:37] PID:279 … PROC:agent-app-leak P_CPU:0.0% RSS:95.8MB  P_MEM:0.15% THREADS:1 STATE:S
[2026-10-21 22:19:40] PID:279 … PROC:agent-app-leak P_CPU:0.0% RSS:120.8MB P_MEM:0.19% THREADS:1 STATE:S
[2026-10-21 22:19:43] PID:279 … PROC:agent-app-leak P_CPU:0.0% RSS:145.8MB P_MEM:0.23% THREADS:1 STATE:S
[2026-10-21 22:19:45] ERROR: process 'agent-app-leak' is not running
```

위 RSS 값을 시간순 그래프로 그리면 이렇다.

```mermaid
xychart-beta
    title "oom-before-128-a: RSS(MB) — 3초마다 +25MB, 128MB 한도 넘자 종료"
    x-axis ["+2s", "+5s", "+8s", "+11s", "+14s", "+17s"]
    y-axis "RSS (MB)" 0 --> 160
    line [20.8, 45.8, 70.8, 95.8, 120.8, 145.8]
```

- **CPU 는 0% 근처로 평탄**, 메모리만 직선으로 오른다 → CPU 문제가 아니라 메모리를 쌓기만 하는 문제다.
- 시스템 전체 MEM% 는 53.5% → 54.0% 로 거의 안 움직였다(호스트 RAM 62GB 에서 150MB 는 0.2%). **누수는 시스템 % 가 아니라 프로세스 RSS 로 봐야 보인다.**

### 2-2. 프로그램 실행 로그 — 종료 직전/직후
출처는 [`oom-before-128-a.app.log`](../logs/oom/oom-before-128-a.app.log).

```text
2026-10-21 22:19:40,996 [INFO] [MemoryWorker] Current Heap: 125MB
2026-10-21 22:19:43,998 [INFO] [MemoryWorker] Current Heap: 150MB
2026-10-21 22:19:43,998 [CRITICAL] [MemoryGuard] Memory limit exceeded (150MB >= 128MB) / (Recommend Over 256MB)
2026-10-21 22:19:43,998 [CRITICAL] [MemoryGuard] Self-terminating process 279 to prevent system instability.

>>> [SYSTEM] SELF-TERMINATED (Memory Limit Exceeded) <<<

Script done on 2026-10-21 22:19:44+09:00 [COMMAND_EXIT_CODE="137"]
```
종료 코드 **137 = 128 + 9(SIGKILL)**. 오류(예외)로 넘어진 게 아니라 **스스로 SIGKILL 을 보낸 것**이다.

### 2-3. 시스템 도구 — ps
출처는 [`oom-before-128-a.ps.log`](../logs/oom/oom-before-128-a.ps.log).

```text
[2026-10-21 22:19:28] PID:279 STAT:SN+ %CPU(누적평균):2.4 RSS:20.8MB NLWP:1 ETIME:00:01
[2026-10-21 22:19:37] PID:279 STAT:SN+ %CPU(누적평균):0.3 RSS:95.8MB NLWP:1 ETIME:00:10
[2026-10-21 22:19:43] PID:279 STAT:SN+ %CPU(누적평균):0.3 RSS:145.8MB NLWP:1 ETIME:00:16
```
`STAT:SN` = 잠자는 중(S) + nice 값이 양수(N, 앱이 스스로 `nice=10` 으로 낮춤). 스레드 1개. 바쁘지 않은데 메모리만 커진다.

## 3. Root Cause Analysis (원인 분석)

**증거로 본 원인.** 할당량이 시간에 정확히 비례한다(3초당 25MB, 기울기 일정). 줄어드는 구간이 한 번도 없다.
→ 앱이 일정 주기로 메모리를 잡고(`Current Heap` 증가) **해제하지 않는 누수(leak)** 다.
한도(128MB)를 넘는 첫 측정(150MB)에서 MemoryGuard 가 자기 PID 에 SIGKILL 을 보냈다.

**관련 OS 동작 원리.**

```mermaid
flowchart LR
    subgraph VA["프로세스 가상 주소 공간"]
        T["코드(Text)"] --> D["전역 데이터"] --> H["힙(Heap) ↑<br/>malloc / 파이썬 객체"] --> G["…빈 공간…"] --> S["스택 ↓<br/>함수 호출"]
    end
    H -- "페이지를 처음 만질 때<br/>페이지 폴트" --> RAM[("물리 메모리(RSS)")]
    RAM -- "모자라면" --> K["커널: 페이지 회수·스왑<br/>그래도 없으면 OOM Killer"]
```

- 프로세스 메모리는 코드·데이터·**힙**·스택으로 나뉜다. 실행 중 만드는 객체는 힙에 쌓인다. 해제하지 않으면 힙이 계속 자란다.
- 커널은 힙을 실제로 **처음 쓸 때** 물리 페이지를 붙인다. 그래서 RSS(실제 차지한 물리 메모리)가 계단처럼 오른다.
- 이 상태가 계속되면 시스템 전체가 영향을 받는다. 먼저 페이지 캐시가 밀려나고, 다음에 스왑이 일어나 **모든 프로세스가 느려진다**.
  끝내 메모리가 바닥나면 커널 **OOM Killer** 가 점수가 높은 프로세스를 골라 죽인다. 엉뚱한 프로세스(DB 등)가 희생될 수 있다.
- 이 앱의 **MemoryGuard** 는 그 상황을 앞질러, 정해 둔 한도에서 **자기 자신만** 끝낸다. 시스템 전체를 지키는 「퓨즈」다. 대신 서비스는 예고 없이 멈춘다.
- MemoryGuard 의 판정은 **같거나 넘으면(>=)** 이다. `MEMORY_LIMIT=200` 은 정확히 200MB 에서 종료됐다.
  근거: [`oom-before-200-c.app.log`](../logs/oom/oom-before-200-c.app.log) `Memory limit exceeded (200MB >= 200MB)`.

## 4. Workaround & Verification (조치 및 검증)

**조치.** 실행 환경 변수 `MEMORY_LIMIT` 만 올렸다(코드·바이너리는 그대로). CPU_MAX_OCCUPY=50, MULTI_THREAD_ENABLE=false 는 고정.
`run_case.sh` 가 실행마다 `export MEMORY_LIMIT=…` 으로 넘긴다. 상시 적용하려면 `/etc/profile.d/agent-app.sh` 나 `~/.bash_profile` 에 같은 줄을 둔다.

**Before & After — 5회 실행.** 이 표는 `scripts/summarize.sh` 출력이다.

| 실행 | MEMORY_LIMIT | 결과 | 생존 시간(앱 로그 첫~마지막) | 마지막 Heap |
|---|---:|---|---:|---|
| oom-before-128-a | 128 | 💥 SELF-TERMINATED | **17초** | 150MB ≥ 128 |
| oom-before-128-b | 128 | 💥 SELF-TERMINATED | **17초** | 150MB ≥ 128 (재현) |
| oom-before-200-c | 200 | 💥 SELF-TERMINATED | 23초 | 200MB ≥ 200 |
| oom-after-256 | 256 | 💥 SELF-TERMINATED | 32초 | 275MB ≥ 256 |
| **oom-after-512** | **512** | ✅ **150초 관측 내내 생존** | 149초+ (관측 종료로 끊음) | 525MB 에서 2번 「Cache Flushed」 후 회복 |

```mermaid
xychart-beta
    title "MEMORY_LIMIT 별 생존 시간(초) — 512 는 관측 150초 동안 살아 있음"
    x-axis ["128 (a)", "128 (b)", "200", "256", "512"]
    y-axis "생존 시간(초)" 0 --> 160
    bar [17, 17, 23, 32, 149]
```

- 한도를 올리면 그만큼 늦게 죽는다. 25MB/3초 기울기라 생존 시간 ≈ (한도 ÷ 25MB) × 3초 다.
  128→17초, 200→23초, 256→32초로, 한도가 2배일 때 시간도 약 2배였다. **누수 자체는 그대로**라는 뜻이다.
- **512MB 는 동작이 달라졌다.** 256 까지는 자원 점검이 `[ WARNING: Recommend Over 256MB ]` 였고, 512 에서 처음 `[ OK ]` 가 됐다.
  앱이 한도(525MB)에 닿자 죽지 않고 `Memory Usage Reached Limit (525MB). Starting cleanup... → Memory Cache Flushed. Process Stabilized.` 로 캐시를 비웠다.
  RSS 가 **521MB → 21MB** 로 떨어진 뒤 다시 오르기를 반복했다(22:22:07, 22:23:12 두 번).
  출처: [`oom-after-512.monitor.log`](../logs/oom/oom-after-512.monitor.log).

```text
[2026-10-21 22:22:06] PID:2516 … RSS:521.2MB P_MEM:0.81% THREADS:3 STATE:S
[2026-10-21 22:22:09] PID:2516 … RSS:21.1MB  P_MEM:0.03% THREADS:3 STATE:S   ← Cache Flushed
…
[2026-10-21 22:23:12] PID:2516 … RSS:521.1MB P_MEM:0.81% THREADS:3 STATE:S
[2026-10-21 22:23:15] PID:2516 … RSS:71.1MB  P_MEM:0.11% THREADS:3 STATE:S   ← 두 번째 Flush
```

**근본 해결 제안(선택).**
1. 누수 지점에서 다 쓴 데이터를 버리기(`del`, 컬렉션 `pop`/`clear`). 캐시는 크기 상한이 있는 구조(LRU)로 바꾸기.
2. 「한도에서 자살」 대신 「한도 80% 에서 캐시 비우기」를 기본 정책으로 두기(512 설정에서 이미 하는 일).
3. 관제는 시스템 MEM% 대신 **프로세스 RSS 기울기**에 경보를 걸기. 예: 5분간 RSS 가 단조 증가하면 경고.
   이번에도 시스템 MEM% 는 0.5%p 만 움직였다.
4. 운영에서는 systemd `MemoryMax=`·cgroup 으로 커널 수준 한도를 걸고, 재시작 정책(`Restart=on-failure`)으로 가용성을 지킨다.
