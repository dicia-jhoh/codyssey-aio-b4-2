# [Analysis] 로그 패턴 분석을 통한 스케줄링 알고리즘 추론

> 보너스 과제. 원본 로그: [`logs/bonus/`](../logs/bonus/)
> 바이너리는 열어 보지 않았다. 앱이 찍는 타임스탬프와 리눅스 표준 도구(`ps -L`, `chrt`, `/proc/<PID>/status`)만 근거로 쓴다.

## 1. 로그 관찰 개요

정상 모드(`MEMORY_LIMIT=512 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false`)에서는 작업 스레드 2개가 동시에 돈다.

- `MemoryWorker`: 메모리를 25MB 씩 늘린다.
- `CpuWorker`: 계산 부하를 올렸다 내렸다 한다.

두 스레드의 로그 시각으로 「누가 언제 실행되는가」의 패턴을 찾았다.
대상은 `cpu-after-50` 실행(22:25:47~22:28:23, 148초)의 앱 로그 전체이고, 같은 조건 `deadlock-after-false` 실행으로 교차 확인했다.

## 2. 증거 자료

### 2-1. 앱 로그 스냅샷 — 두 작업이 번갈아 진행된다
출처는 [`cpu-after-50.app.log`](../logs/cpu/cpu-after-50.app.log).

```text
22:25:50,254 [MemoryWorker] Current Heap: 25MB
22:25:50,254 [CpuWorker] Started. Maximum CPU Limit: 50%
22:25:50,254 [CpuWorker] Current Load: 5.00%
22:25:53,256 [MemoryWorker] Current Heap: 50MB       ← Memory 3.002초 뒤
22:25:53,354 [CpuWorker] Current Load: 7.99%         ← CPU 3.100초 뒤
22:25:56,257 [MemoryWorker] Current Heap: 75MB
22:25:56,455 [CpuWorker] Current Load: 15.39%
22:25:59,259 [MemoryWorker] Current Heap: 100MB
…
22:26:14,057 [CpuWorker] Peak reached (50.00%). Starting cooldown...
22:26:17,272 [MemoryWorker] Current Heap: 250MB      ← CPU 쪽이 바빠도 Memory 는 제 박자
22:26:18,158 [CpuWorker] Current Load: 41.58%
…
22:26:50,296 [MemoryWorker] Memory Usage Reached Limit (525MB). Starting cleanup...
22:26:50,300 [System] Memory Cache Flushed. Process Stabilized.
```

### 2-2. 박자 통계 — 47번씩 잰 간격
`awk` 로 같은 스레드 줄끼리의 시간 차를 쟀다.

| 스레드 | 표본 | 평균 간격 | 최소 | 최대 | 해석 |
|---|---:|---:|---:|---:|---|
| MemoryWorker (`Current Heap`) | 47 | 3.087초 | 3.001초 | 5.007초 | 3초 쉬고 일함. 5초는 캐시 비우기(Flush) 직후 1회 |
| CpuWorker (`Current Load`) | 47 | 3.100초 | 3.100초 | 3.101초 | 3초 쉬고 0.1초 계산 → 3.1초 박자가 흔들리지 않음 |

### 2-3. 운영체제가 보는 스레드 — 정책·우선순위·문맥 교환
출처는 [`sched-observe.log`](../logs/bonus/sched-observe.log) — `deadlock-after-false` 실행 중 22:39:54 에 찍었다.

```text
root@b4-lab:~# ps -L -o pid,lwp,cls,rtprio,pri,ni,psr,stat,pcpu,comm -p 20557
    PID     LWP CLS RTPRIO PRI  NI PSR STAT %CPU COMMAND
  20557   20557  TS      -   9  10   3 SNl+  0.2 agent-app-leak
  20557   20632  TS      -   9  10  15 SNl+  0.0 agent-app-leak
  20557   20633  TS      -   9  10   3 SNl+  0.4 agent-app-leak

root@b4-lab:~# chrt -p 20633
pid 20633's current scheduling policy: SCHED_OTHER
pid 20633's current scheduling priority: 0
```

스레드별 상태와 문맥 교환(자발/비자발) 횟수:

```text
TID 20557 state=S vol=21 nonvol=1
TID 20632 state=S vol=8  nonvol=0
TID 20633 state=S vol=18 nonvol=4
— 10초 뒤 —
TID 20557 state=S vol=21 nonvol=1      ← 메인: 기다리기만 함
TID 20632 state=S vol=11 nonvol=0      ← 스스로 잠듦(+3) — 3초마다 sleep
TID 20633 state=S vol=29 nonvol=19     ← 스스로 잠듦(+11) + 빼앗김(+15)
```
- `CLS TS` = `SCHED_OTHER`(일반 시분할), 세 스레드 모두 **같은 nice 10 · 같은 우선순위**다. 실시간 우선순위(RTPRIO)는 없다.
- `nonvoluntary_ctxt_switches`(비자발적 문맥 교환)는 스레드가 아직 더 돌고 싶은데 **스케줄러가 시간 조각을 회수해 다른 스레드에 넘긴 횟수**다.
  계산 폭주를 하는 스레드(20633)에서만 10초에 15번 늘었다.

## 3. 패턴 분석 및 결론

* **FCFS(먼저 온 것 끝까지) 아님** — `MemoryWorker` 가 25MB → 525MB 일을 끝내기 전에 `CpuWorker` 의 줄이 매번 끼어든다. 22:25:50 부터 0.1~0.9초 간격으로 번갈아 찍힌다. 한 작업이 CPU 를 쥐고 끝까지 가는 모습이 없다.
* **우선순위(Priority) 아님** — 두 스레드 모두 같은 TS 정책·같은 nice 10 이다. 실제 박자도 둘 다 3초 남짓으로 일정하다. CpuWorker 가 최고 부하(50%)일 때도 MemoryWorker 박자는 3.00x 초를 지켰다(22:26:14~22:26:17). 한쪽이 굶거나 밀리는 모습이 없다.
* **라운드 로빈(시간 할당 후 반납) 계열** — 실행 가능한 스레드에 차례로 짧은 시간 조각을 준다. 조각을 다 쓰면 강제로 넘긴다. 근거는 셋이다.
  - 계산 스레드의 비자발적 문맥 교환이 늘었다(시간 조각 회수).
  - 두 작업이 섞여 진행된다.
  - 같은 우선순위끼리 공평하다.

최종 결론: 리눅스 기본 스케줄러(`SCHED_OTHER` — CFS, 커널 6.6 이후 EEVDF)에 따른 **공평 시분할(라운드 로빈 계열)** 로 추론한다.
엄밀히는 고정 길이 조각을 도는 교과서식 RR 이 아니다. 각 스레드의 「덜 받은 만큼 먼저」를 따지는 공정 큐다. 같은 우선순위끼리는 RR 과 같은 결과를 낸다.
(파이썬 스레드는 한 번에 하나만 바이트코드를 돌리는 GIL 을 5ms 마다 넘기므로, 프로세스 안에서도 RR 비슷한 교대가 한 번 더 일어난다.)

## 4. 장단점과 어울리는 서비스

| 알고리즘 | 장점 | 단점 | 어울리는 서비스 |
|---|---|---|---|
| **RR·공평 시분할(이 앱)** | 누구도 굶지 않는다. 짧은 요청의 응답 시간이 고르다(대화형·웹에 유리) | 문맥 교환 비용. 긴 계산은 조각나 총 처리 시간이 늘 수 있다 | 웹 API 서버·대화형 셸 — 많은 사용자의 짧은 요청을 공평하게 |
| FCFS | 구현이 단순하고 교환 비용이 거의 없다 | 앞의 긴 작업 하나가 뒤의 짧은 작업을 모두 붙잡는다(호위 효과) | 배치 서버·작업 큐 — 순서가 중요하고 응답 시간보다 처리량이 중요할 때 |
| Priority | 급한 일을 먼저 끝낸다(실시간 제어) | 낮은 우선순위가 굶을 수 있다(에이징으로 보완) | 장비 제어·오디오·결제 승인처럼 마감이 있는 일 |

이 앱은 응답성(포트 15034 서비스)과 백그라운드 작업(메모리·계산)을 함께 돌린다. 그래서 공평 시분할이 맞다.
다만 계산 폭주가 길어지면 같은 코어의 요청 처리가 시간 조각만큼 늦어진다. 그래서 앱은 스스로 `nice=10` 으로 양보했다. 그 결과가 2-3 의 `NI 10` 이다.
