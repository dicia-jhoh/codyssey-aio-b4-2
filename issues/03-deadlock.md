# [Bug] Deadlock - MULTI_THREAD_ENABLE=true 에서 두 작업 스레드가 서로의 락을 기다리며 영원히 멈춘다(PID 는 살아 있고 로그·CPU·메모리 모두 정지)

> 라벨: `bug` `deadlock` `concurrency` · 환경: Ubuntu 24.04 컨테이너(`b4-ubuntu`), agent-admin 계정, 2026-10-21
> 원본 로그: [`logs/deadlock/`](../logs/deadlock/)

## 1. Description (현상 설명)

| 육하원칙 | 내용 |
|---|---|
| 누가(무엇이) | `agent-app-leak` (PID 18141) 안의 `Worker-Thread-1`, `Worker-Thread-2` |
| 언제 | 22:31:12 시작 → 7초 뒤 22:31:19 두 스레드 시작 → **22:31:21 이후 로그 0줄**(관측 종료 22:32:13 까지 52초간) |
| 어디서 | 실습 컨테이너 `b4-ubuntu`, 포트 15034 (LISTEN 은 유지) |
| 무엇을 | 프로세스가 죽지도 않고 일하지도 않는 **무응답** 상태 |
| 어떻게 | 스레드 1은 `Shared_Memory_A`, 스레드 2는 `Socket_Pool_B` 를 잡은 채 서로 상대 것을 기다린다(`WAITING … (Status: BLOCKED)`). CPU 0%, RSS 21.1MB 고정, 문맥 교환 횟수도 그대로 |
| 왜 | 두 스레드가 **반대 순서로** 락을 잡는다(A→B, B→A). 교착상태 4조건이 모두 성립 |

조건: `MEMORY_LIMIT=512 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=true`. 시작 화면이 경고했다.

```text
 [ THREAD ] Concurrency: True 		[ WARNING ]
--------------------------------------------------
 >>> SYSTEM WARNING: POTENTIAL DEADLOCK IN CONCURRENT MODE.
```
두 번째 실행(`deadlock-before-true-b`, 22:39)도 똑같은 4줄에서 멈췄다 — **재현율 2/2**.

## 2. Evidence & Logs (증거 자료)

### 2-1. PID 는 살아 있다 — `ps -ef`, `pstree`
출처는 [`deadlock-before-true-a.observe.log`](../logs/deadlock/deadlock-before-true-a.observe.log) — 관측 시각 22:31:39 (로그가 멈추고 18초 뒤).

```text
root@b4-lab:~# ps -ef | grep '[a]gent-app-leak'
agent-a+   18134       1  0 22:31 ?        00:00:00 script -qfec /home/agent-admin/agent-app/agent-app-leak …
agent-a+   18136   18134  0 22:31 pts/0    00:00:00 /home/agent-admin/agent-app/agent-app-leak
agent-a+   18141   18136  0 22:31 pts/0    00:00:00 /home/agent-admin/agent-app/agent-app-leak

root@b4-lab:~# pstree -p -a 18136
agent-app-leak,18136
  `-agent-app-leak,18141
      |-{agent-app-leak},18307
      `-{agent-app-leak},18308
```
18136 은 압축 풀기용 부모, 18141 이 실제 파이썬 프로세스, `{…}` 두 개(18307·18308)가 작업 스레드다.

### 2-2. CPU·메모리 변화 없음 — `ps -L`, `top -H`, monitor.sh

```text
root@b4-lab:~# ps -L -o pid,lwp,stat,pcpu,rss,etime,comm -p 18141
    PID     LWP STAT %CPU   RSS     ELAPSED COMMAND
  18141   18141 SNl+  0.1 21604       00:27 agent-app-leak
  18141   18307 SNl+  0.0 21604       00:20 agent-app-leak
  18141   18308 SNl+  0.0 21604       00:20 agent-app-leak

root@b4-lab:~# top -H -b -n 2 -d 3 -p 18141   (두 번째 화면)
    PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
  18141 agent-a+  30  10  174592  21604  12000 S   0.0   0.0   0:00.03 agent-a+
  18307 agent-a+  30  10  174592  21604  12000 S   0.0   0.0   0:00.00 agent-a+
  18308 agent-a+  30  10  174592  21604  12000 S   0.0   0.0   0:00.00 agent-a+
```
세 스레드 모두 `S`(잠듦), %CPU 0.0, 작업 스레드의 누적 CPU 시간 `0:00.00`.
`monitor.sh` 기록도 같다([`deadlock-before-true-a.monitor.log`](../logs/deadlock/deadlock-before-true-a.monitor.log)).

```text
[2026-10-21 22:31:19] PID:18141 … P_CPU:1.0% RSS:21.1MB … THREADS:3 STATE:S   ← 스레드 2개 생김
[2026-10-21 22:31:22] PID:18141 … P_CPU:0.0% RSS:21.1MB … THREADS:3 STATE:S
[2026-10-21 22:31:28] PID:18141 … P_CPU:0.0% RSS:21.1MB … THREADS:3 STATE:S
[2026-10-21 22:31:37] PID:18141 … P_CPU:0.0% RSS:21.1MB … THREADS:3 STATE:S   ← 18초째 그대로
```

**결정적 증거 — 문맥 교환 횟수가 멈췄다.** 스레드가 잠깐씩이라도 깨어나 일하면(폴링·타이머) `voluntary_ctxt_switches` 가 늘어난다. 10초 사이에 하나도 늘지 않았다 → 아무도 깨워 주지 않는 대기다.

```text
TID 18141  state=S  voluntary_ctxt_switches=10
TID 18307  state=S  voluntary_ctxt_switches=18
TID 18308  state=S  voluntary_ctxt_switches=23
— 10초 뒤 —
TID 18141  state=S  voluntary_ctxt_switches=10
TID 18307  state=S  voluntary_ctxt_switches=18
TID 18308  state=S  voluntary_ctxt_switches=23
```

### 2-3. 마지막 로그 지점 — `WAITING … BLOCKED`
출처는 [`deadlock-before-true-a.app.log`](../logs/deadlock/deadlock-before-true-a.app.log).

```text
22:31:19,245 [INFO] [Worker-Thread-1] Process Started. Attempting to lock [Shared_Memory_A]...
22:31:19,245 [INFO] [AgentWorker][Worker-Thread-2] Process Started. Attempting to lock [Socket_Pool_B]...
22:31:19,245 [INFO] [AgentWorker] Waiting for worker threads to complete transactions...
22:31:19,245 [INFO] [AgentWorker][Worker-Thread-1] LOCK ACQUIRED: [Shared_Memory_A]. (Holding...)
22:31:19,245 [INFO] [AgentWorker][Worker-Thread-2] LOCK ACQUIRED: [Socket_Pool_B]. (Holding...)
22:31:21,246 [INFO] [AgentWorker][Worker-Thread-1] Need resource [Socket_Pool_B] to finish job.
22:31:21,246 [INFO] [AgentWorker][Worker-Thread-2] Need resource [Shared_Memory_A] to write logs.
22:31:21,246 [INFO] [AgentWorker][Worker-Thread-1] WAITING for [Socket_Pool_B]... (Status: BLOCKED)
22:31:21,246 [INFO] [AgentWorker][Worker-Thread-2] WAITING for [Shared_Memory_A]... (Status: BLOCKED)
```
`wc -l` 로 센 앱 로그 줄 수는 43 → 20초 뒤에도 43 이다(마지막 줄 시각 22:31:21, 확인 시각 22:32:12).

### 2-4. 신호에 대한 반응 — 「Ctrl+C 로는 안 꺼진다」
`stop_leak.sh` 는 SIGINT → SIGTERM → SIGKILL 순으로 보낸다.

```text
[22:32:13] SIGINT → 18136 18141
[22:32:18] SIGINT 후에도 살아 있음
[22:32:18] SIGTERM → 18136 18141
[22:32:19] SIGTERM 로 종료됨
```
SIGINT(Ctrl+C)를 받아도 5초 동안 끝나지 않았다. 메인 스레드가 `Waiting for worker threads…` 에서 작업 스레드가 끝나기를 기다린다. 그 작업 스레드들은 영원히 끝나지 않으므로 「정상 종료」 경로가 막혀 있다. 운영에서 이런 앱은 SIGTERM/SIGKILL 로만 끌 수 있다.

## 3. Root Cause Analysis (원인 분석)

**로그로 그린 대기 그래프(Wait-for graph).**

```mermaid
flowchart LR
    T1(["Worker-Thread-1"]) -- "잡고 있음(Holding)" --> A[["Shared_Memory_A"]]
    T2(["Worker-Thread-2"]) -- "잡고 있음(Holding)" --> B[["Socket_Pool_B"]]
    T1 -. "기다림(BLOCKED)" .-> B
    T2 -. "기다림(BLOCKED)" .-> A
```
화살표를 따라가면 T1 → B → T2 → A → T1 로 **원(cycle)** 이 생긴다. 원 안의 누구도 먼저 놓지 않으므로 아무도 진행하지 못한다.

**교착상태 4조건이 이 로그에서 모두 성립한다.**

| 조건 | 뜻 | 이 로그의 근거 |
|---|---|---|
| 상호 배제 (Mutual Exclusion) | 자원은 한 번에 한 스레드만 쓴다 | `LOCK ACQUIRED … (Holding...)` — 락은 독점. `Strict resource locking is enabled` |
| 점유 대기 (Hold and Wait) | 잡은 것을 놓지 않은 채 다른 것을 기다린다 | 스레드 1: A 를 Holding 하면서 `WAITING for [Socket_Pool_B]` |
| 비선점 (No Preemption) | 남이 잡은 락을 강제로 뺏을 수 없다 | 52초 동안 아무도 풀지 않음, 타임아웃 없음(문맥 교환 0 증가) |
| 순환 대기 (Circular Wait) | 대기가 원을 이룬다 | T1 은 B 를, T2 는 A 를 기다린다 |

**식사하는 철학자 비유.** 원탁에 철학자 둘과 젓가락 둘이 있다. 두 사람이 **동시에 왼쪽 젓가락을 집고** 오른쪽 것을 기다리면 아무도 밥을 먹지 못한다.
여기서는 철학자 = 스레드, 젓가락 = `Shared_Memory_A`·`Socket_Pool_B` 다. 둘 다 같은 순간(22:31:19,245) 각자 하나씩 집었다.

**OS 관점 — 왜 「살아 있는데 아무것도 안 하나」.**
- 락을 기다리는 스레드는 커널의 **대기 큐(wait queue)** 에서 잠든다(`S`). 스케줄러는 실행 가능한(Runnable) 스레드에게만 CPU 를 준다. 그래서 CPU 0%, 문맥 교환 0 이다.
- 프로세스는 종료되지 않았으므로 PID·포트(15034 LISTEN)·메모리는 그대로다. **헬스체크가 「프로세스·포트」만 보면 정상으로 오판**한다.
  실제로 이때 monitor.sh 의 Health Check 는 `[OK]` 였다. 「로그가 N초 동안 안 늘면 경고」 같은 **진행(liveness) 지표**가 따로 필요한 이유다.
- 커널은 사용자 공간 락(파이썬 `threading.Lock` → futex)의 교착을 스스로 풀지 않는다. 풀어 줄 주체는 앱 자신이나 운영자다.

## 4. Workaround & Verification (조치 및 검증)

**조치.** `MULTI_THREAD_ENABLE=false` 로 바꿔 동시 실행을 끄고 같은 조건으로 120초 관측했다(MEMORY_LIMIT=512, CPU_MAX_OCCUPY=50).

| 실행 | MULTI_THREAD_ENABLE | 결과 | 앱이 일한 시간 / 관측 시간 | 앱 작업 로그 줄 | 마지막 로그 |
|---|---|---|---:|---:|---|
| deadlock-before-true-a | true | 🧊 **멈춤**(PID 생존) | **9초** / 27초 + 관찰 35초 | 4줄 뒤 0 | `WAITING for [Shared_Memory_A]... (Status: BLOCKED)` |
| deadlock-before-true-b | true | 🧊 **멈춤**(재현) | **9초** / 21초 | 4줄 뒤 0 | 같은 4줄에서 정지 |
| **deadlock-after-false** | **false** | ✅ **정상 진행** | **119초** / 120초 | 87줄(Memory·Cpu 번갈아) | `[MemoryWorker] Current Heap: 500MB` (끄는 순간까지 진행) |

- 「앱이 일한 시간」(앱 로그 첫~마지막 시각)이 관측 시간보다 크게 짧으면 = 프로세스는 있는데 일을 안 한다는 뜻이다. Before 는 9초에서 멈췄고, After 는 관측 시간과 같다.
- After 의 monitor.sh 기록 40줄 중 39줄이 `THREADS:3 STATE:S` 였고(첫 줄만 스레드 생성 전 1), `ERROR` 0 줄이다.
  출처: [`deadlock-after-false.monitor.log`](../logs/deadlock/deadlock-after-false.monitor.log).
- 동시 실행을 끄면 워커가 락 A·B 를 동시에 붙잡는 일이 없다. 그래서 교착이 생기지 않는다. 단, 이것은 **기능을 끈 임시 조치**다. 동시 처리량은 잃는다.

**근본 해결 제안(선택).**
1. **락 순서 고정** — 모든 스레드가 항상 A → B 순서로 잡는다. 순환 대기 조건이 깨진다(가장 간단하고 확실).
2. **타임아웃 있는 획득** — `lock.acquire(timeout=…)` 이 실패하면 잡은 것을 놓고 잠시 뒤 재시도한다. 점유 대기·비선점 조건을 깬다.
3. **한 번에 둘 다** — 두 자원을 묶은 상위 락 하나로 보호하거나, 필요한 자원을 한꺼번에 요청한다.
4. **관제** — 앱 로그 마지막 줄 시각을 monitor.sh 가 보고 「N초 이상 정지 + 프로세스 생존」이면 `[WARNING] possible hang` 을 낸다.
