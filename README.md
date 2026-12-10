<div align="center">

# 🚑 컴퓨터가 갑자기 느려지거나 멈췄을 때 원인 찾아 고치기

### 메모리 누수 · CPU 과점유 · 교착상태 — 일부러 일으키고, 도구로 진찰하고, 환경 변수로 응급처치한 기록

![Mission](https://img.shields.io/badge/Mission-B4--2%20%C2%B7%20185005-222222)
![Ubuntu](https://img.shields.io/badge/Ubuntu-24.04%20(Docker)-E95420?logo=ubuntu&logoColor=white)
![Bash](https://img.shields.io/badge/Tools-Bash%20%C2%B7%20ps%20%C2%B7%20top%20%C2%B7%20pstree%20%C2%B7%20kill-4EAA25?logo=gnubash&logoColor=white)
![Runs](https://img.shields.io/badge/Runs-14%20(OOM%205%20%C2%B7%20CPU%206%20%C2%B7%20Deadlock%203)-1F6FEB)
![Issues](https://img.shields.io/badge/Issues-3%20reports-FF385C)
![Tests](https://img.shields.io/badge/Tests-18%20passed-2EA44F)
![Bonus](https://img.shields.io/badge/Bonus-1%2F1-FF385C)

경남 AI/SW 기초 · Linux와 OS

| 증상 | 조건(Before) | 결과 | 조치(After) | 결과 |
|---|---|---|---|---|
| 💾 메모리 누수 → OOM | `MEMORY_LIMIT=128` | 17초 만에 `SELF-TERMINATED` | `MEMORY_LIMIT=512` | 150초 내내 생존(캐시 비우기로 회복) |
| 🔥 CPU 과점유 | `CPU_MAX_OCCUPY=100` | 27초 만에 `WATCHDOG … SIGTERM` | `CPU_MAX_OCCUPY=50` | 150초 내내 생존(50% 에서 쉬었다 감) |
| 🧊 교착상태 | `MULTI_THREAD_ENABLE=true` | 9초 뒤 로그·CPU 정지, PID 는 생존 | `MULTI_THREAD_ENABLE=false` | 120초 내내 진행 |

</div>

---

## 🧒 쉽게 말하면

> 아픈 사람(프로그램)을 병원에 데려왔다. 증상은 세 가지다.
> **배가 계속 불러 오다 쓰러진다**(메모리 누수), **열이 끓어 오르다 쓰러진다**(CPU 과점유), **눈은 뜨고 있는데 꼼짝을 안 한다**(교착상태).
> 의사는 몸을 열어 보지 않는다(바이너리 분해 금지). 대신 **체온계·청진기**(`ps`·`top`·`monitor.sh`)로 재고, 증상이 언제 어떻게 나왔는지 **진료 기록**(GitHub Issue)을 쓴다.
> 그리고 **약 처방**(환경 변수 조정)을 바꿔 다시 재 보고, 나아졌는지 Before/After 로 비교한다.

| 병원 | 이 과제 |
|---|---|
| 환자 | 제공 앱 `agent-app-leak` |
| 체온계·청진기 | `monitor.sh`(B4-1 것에 프로세스 수치를 더함), `ps`, `top`, `pstree`, `/proc` |
| 진료 기록 | [`issues/01-oom.md`](issues/01-oom.md) · [`issues/02-cpu.md`](issues/02-cpu.md) · [`issues/03-deadlock.md`](issues/03-deadlock.md) |
| 처방 | `MEMORY_LIMIT` · `CPU_MAX_OCCUPY` · `MULTI_THREAD_ENABLE` |

> [!TIP]
> **처음이면 [준비물](#-준비물) → [따라 하기](#-따라-하기) 두 절만 보면 된다.** 이 과제의 진짜 결과물은 [`issues/`](issues/) 의 리포트 3건이다.

> [!IMPORTANT]
> **B4-1 을 먼저 끝낸 컨테이너가 필요하다.** 계정·폴더·환경 변수·키 파일을 B4-1 에서 만들었다. 이 과제는 그 위에 앱만 바꿔 얹는다.
> B4-1 저장소의 README 「따라 하기」 1~5단계(컨테이너 기동 → `00`~`05` setup)까지 하면 된다.

## 📚 목차
- 처음 하는 사람: [쉽게 말하면](#-쉽게-말하면) · [준비물](#-준비물) · [따라 하기](#-따라-하기) · [용어 사전](#-용어-사전)
- 과제 기록: [1. 사전 준비](#1-사전-준비-사항) · [2. 메모리 누수](#2-메모리-누수-원인-규명-및-리포팅) · [3. CPU 과점유](#3-cpu-과점유-분석-및-리포팅) · [4. 교착상태](#4-교착상태deadlock-진단-및-리포팅) · [보너스](#-보너스--스케줄링-알고리즘-추론) · [설명](#-설명) · [파일 구성·테스트](#-파일-구성과-테스트) · [이렇게 해석했다](#-이렇게-해석했다)

## 🧰 준비물

| 필요한 것 | 어떻게 확인하나 | 없으면 |
|---|---|---|
| ⌨️ 터미널 | Windows: `PowerShell` · macOS: `터미널` · Linux: `Ctrl + Alt + T` | 모든 컴퓨터에 있다 |
| 🐳 Docker | `docker --version` | [Docker Desktop](https://www.docker.com/products/docker-desktop/) / [Docker Engine](https://docs.docker.com/engine/install/) |
| 🧱 B4-1 컨테이너 `b4-lab` | `docker ps -a --filter name=b4-lab` 에 한 줄이 보이면 OK | B4-1 README 따라 하기 1~5단계 |
| 📦 제공 앱 `agent-app-leak` | 미션 페이지 첨부 **「제공 앱」** zip | 풀어서 나온 `agent-app-leak` 을 이 저장소 폴더에 둔다(저장소에는 없다) |
| 🐍 Python 3 (선택) | `python3 --version`(Windows 는 `python --version`) | 시험(tests)을 돌릴 때만 |

- Linux 에서는 `docker` 앞에 `sudo` 가 필요할 수 있다.
- 이 문서의 명령은 macOS·Linux 기준으로 `python3` 라고 썼다. **Windows 에서는 `python3` 대신 `python` 이라고 친다.**
- `root@b4-lab:/#` 프롬프트에서 치는 명령은 **컨테이너 안**에서 친다.

## 🚶 따라 하기
30분쯤 걸린다(대부분 앱이 쓰러지거나 버티는 것을 기다리는 시간). 숫자·시각·PID 는 실행마다 다르다. **흐름과 문구**가 같으면 성공이다.

1. **저장소를 받고 `agent-app-leak` 을 폴더에 넣는다.** 터미널에서 그 폴더로 들어가 확인한다.
   ```bash
   # 저장소 폴더 안에서 파일 목록 보기
   ls
   ```
   👀 `agent-app-leak` 과 `monitor.sh`, `scripts`, `issues` 가 보이면 된다.
   ```text
   README.md  agent-app-leak  issues  logs  monitor.sh  scripts  setup  tests
   ```

2. **B4-1 컨테이너를 켜고, 이 폴더를 그 안 `/opt/b4-2` 로 복사한다.**
   ```bash
   # 멈춰 있으면 켜고(이미 켜져 있어도 괜찮다), 저장소를 컨테이너 안으로 복사
   docker start b4-lab
   docker cp . b4-lab:/opt/b4-2
   ```
   👀 `docker start` 는 컨테이너 이름을 한 줄 찍는다. `docker cp` 는 성공하면 `Successfully copied …` 를 찍거나 아무 말이 없다.
   ```text
   b4-lab
   ```
   🆘 `No such container: b4-lab` → B4-1 컨테이너를 지웠다. B4-1 따라 하기 1~5단계를 다시 한다. 두 번째로 복사해도 `/opt/b4-2` 안에 폴더가 겹쳐 생기지 않고 파일이 덮어써진다(실측).

3. **컨테이너 안으로 들어가 방화벽을 다시 켜고 B4-2 준비 스크립트를 돌린다.**
   컨테이너에는 systemd 가 없어서, 껐다 켜면 방화벽이 저절로 다시 켜지지 않는다(실측 — [`logs/00-firewall-restore.log`](logs/00-firewall-restore.log)).
   ```bash
   # 컨테이너 셸로 들어가기
   docker exec -it b4-lab bash
   ```
   이제 프롬프트가 `root@b4-lab:/#` 로 바뀐다. 이어서 아래를 친다.
   ```bash
   # 방화벽 상태 확인 → 다시 켜기 → B4-2 준비(앱 설치·기록 폴더)
   ufw status | head -1
   ufw --force enable
   bash /opt/b4-2/setup/10-leak-app.sh
   ```
   👀 껐다 켠 컨테이너라면 첫 줄이 `Status: inactive` 다. `enable` 뒤에는 active 가 되고, 준비 스크립트가 아래처럼 끝난다.
   ```text
   Status: inactive
   Firewall is active and enabled on system startup
   ==> 저장소 권한 정리: /opt/b4-2 (root 소유, 다른 계정은 읽기·실행만)
   ==> B4-1 agent-app 정리(15034 를 비운다)
   실행 중인 agent-app(-leak) 없음
   ==> agent-app-leak 설치
   -rwxr-x--- 1 agent-admin agent-core 7931880 Oct 21 22:19 /home/agent-admin/agent-app/agent-app-leak
   ==> 실험 기록 폴더 /var/log/agent-app/b4-2
   drwxrws---+ 1 agent-admin agent-core 0 Oct 21 22:19 /var/log/agent-app/b4-2
   ```
   🆘 `[ERROR] agent-admin 이 없다` → B4-1 setup 을 안 한 컨테이너다. `[ERROR] 제공 앱이 없다` → 1단계에서 `agent-app-leak` 을 폴더에 안 넣었다.

4. **💾 메모리 누수를 일으킨다 — `MEMORY_LIMIT=128`.** `run_case.sh <이름> <최대 초> <변수=값…>` 는 앱을 agent-admin 으로 켠다.
   켠 뒤 3초마다 `monitor.sh`·`ps` 로 재고, 끝나면 생존 시간을 요약한다.
   ```bash
   # 4-1) OOM 재현 — 128MB 한도(앱 권장 256MB 초과보다 작다)
   cd /opt/b4-2/scripts
   bash run_case.sh oom-before-128-a 120 MEMORY_LIMIT=128 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false
   ```
   👀 20초쯤 뒤 `result=DIED` 로 끝난다.
   ```text
   [2026-10-21 22:19:26] START oom-before-128-a MEMORY_LIMIT=128 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false (interval 3s, max 120s)
   name=oom-before-128-a
   env=MEMORY_LIMIT=128 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false
   start=2026-10-21 22:19:26
   end=2026-10-21 22:19:45
   result=DIED
   wall_seconds=18
   app_log_first=2026-10-21 22:19:26
   app_log_last=2026-10-21 22:19:43
   app_log_span_seconds=17
   ```
   이제 무엇이 늘었고 왜 죽었는지 본다.
   ```bash
   # 4-2) 메모리(RSS)가 3초마다 얼마나 늘었나 + 앱이 남긴 마지막 말
   grep -o 'RSS:[0-9.]*MB' /var/log/agent-app/b4-2/oom-before-128-a.monitor.log | tr '\n' ' '; echo
   tr -d '\r' < /var/log/agent-app/b4-2/oom-before-128-a.app.log | grep -E 'MemoryGuard|SELF'
   ```
   👀 RSS 가 25MB 씩 오르다 한도를 넘자 MemoryGuard 가 스스로 끝냈다.
   ```text
   RSS:20.8MB RSS:45.8MB RSS:70.8MB RSS:95.8MB RSS:120.8MB RSS:145.8MB
   2026-10-21 22:19:43,998 [CRITICAL] [MemoryGuard] Memory limit exceeded (150MB >= 128MB) / (Recommend Over 256MB)
   2026-10-21 22:19:43,998 [CRITICAL] [MemoryGuard] Self-terminating process 279 to prevent system instability.
   >>> [SYSTEM] SELF-TERMINATED (Memory Limit Exceeded) <<<
   ```
   💬 무슨 뜻? 앱이 메모리를 가져다 쓰기만 하고 돌려주지 않는다(누수). 한도에 닿자 시스템 전체를 지키려고 **자기 자신을** 끝냈다.

5. **💊 처방 — `MEMORY_LIMIT=512` 로 다시 켠다.** 150초 동안 지켜본다.
   ```bash
   # 5) 같은 조건에서 한도만 512 로
   bash run_case.sh oom-after-512 150 MEMORY_LIMIT=512 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false
   ```
   👀 시간이 다 될 때까지 살아 있어 `result=ALIVE`. 끝낼 때는 스크립트가 신호를 보내 끈다.
   ```text
   result=ALIVE
   wall_seconds=150
   app_log_span_seconds=149
   [22:23:35] SIGINT → 2511 2516
   [22:23:40] SIGINT 후에도 살아 있음
   [22:23:40] SIGTERM → 2511 2516
   [22:23:40] SIGTERM 로 종료됨
   ```
   💬 512 에서는 한도에 닿으면 죽지 않고 `Memory Cache Flushed` 로 메모리를 비우고 다시 시작했다. 자세한 수치는 [Issue 01](issues/01-oom.md).

6. **🔥 CPU 과점유 → 처방.** 상한 100 으로 켰다가 50 으로 다시 켠다.
   ```bash
   # 6-1) 상한 100 (권장 50 미만보다 큼)  6-2) 상한 50
   bash run_case.sh cpu-before-100-a 120 MEMORY_LIMIT=512 CPU_MAX_OCCUPY=100 MULTI_THREAD_ENABLE=false
   bash run_case.sh cpu-after-50 150 MEMORY_LIMIT=512 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false
   ```
   👀 앞의 것은 30~50초 사이에 `result=DIED`(부하가 오르는 폭이 실행마다 조금씩 달라 재실행 때는 49초였다), 뒤의 것은 `result=ALIVE` 다. 앞의 것이 왜 죽었는지는 앱 출력 끝에 있다.
   ```bash
   # 6-3) 죽기 직전 3줄
   tr -d '\r' < /var/log/agent-app/b4-2/cpu-before-100-a.app.log | grep -E 'Load|Violated|WATCHDOG' | tail -n 3
   ```
   ```text
   2026-10-21 22:24:34,028 [INFO] [CpuWorker] Current Load: 53.54%
   2026-10-21 22:24:34,128 [CRITICAL] [CpuWorker] CPU Threshold Violated! (53.540000000000006%).
   >>> [SYSTEM] WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM) <<<
   ```
   💬 부하가 50% 를 넘는 순간 감시견(Watchdog)이 SIGTERM 으로 끊었다. 상한을 50 으로 두면 50 에서 쉬었다 가므로 끊기지 않는다. → [Issue 02](issues/02-cpu.md)

7. **🧊 교착상태 — 일부러 멈추게 한 뒤, 살아 있는데 일을 안 하는지 확인한다.** `KEEP=1` 은 시간이 다 돼도 앱을 끄지 않는다.
   ```bash
   # 7-1) 동시 실행 켜기 — 25초 관측 후에도 앱을 남겨 둔다
   KEEP=1 bash run_case.sh deadlock-before-true-a 25 MEMORY_LIMIT=512 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=true
   ```
   👀 `result=ALIVE` 인데 `app_log_span_seconds` 가 25 보다 한참 작다 — 9초 뒤로 앱이 아무 말도 안 했다는 뜻이다.
   ```text
   result=ALIVE
   wall_seconds=27
   app_log_span_seconds=9
   ```
   살아 있는 프로세스 안을 들여다본다.
   ```bash
   # 7-2) 실제 일하는 프로세스(같은 이름 둘 중 나중에 뜬 자식)의 스레드별 상태·CPU, 그리고 마지막 로그 2줄
   ps -L -o pid,lwp,stat,pcpu,rss,etime,comm -p "$(pgrep -n -x agent-app-leak)"
   tr -d '\r' < /var/log/agent-app/b4-2/deadlock-before-true-a.app.log | tail -n 2
   ```
   👀 스레드 3개가 전부 `S`(잠듦)·CPU 0. 마지막 말은 서로를 기다린다는 `BLOCKED` 다.
   ```text
       PID     LWP STAT %CPU   RSS     ELAPSED COMMAND
     18141   18141 SNl+  0.1 21604       00:27 agent-app-leak
     18141   18307 SNl+  0.0 21604       00:20 agent-app-leak
     18141   18308 SNl+  0.0 21604       00:20 agent-app-leak
   2026-10-21 22:31:21,246 [INFO] [AgentWorker][Worker-Thread-1] WAITING for [Socket_Pool_B]... (Status: BLOCKED)
   2026-10-21 22:31:21,246 [INFO] [AgentWorker][Worker-Thread-2] WAITING for [Shared_Memory_A]... (Status: BLOCKED)
   ```
   멈춘 앱을 끄고, 동시 실행을 끈 채 다시 켠다.
   ```bash
   # 7-3) 끄기(Ctrl+C 에 해당하는 SIGINT 는 안 먹고 SIGTERM 에서 꺼진다)  7-4) 처방
   bash stop_leak.sh
   bash run_case.sh deadlock-after-false 120 MEMORY_LIMIT=512 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false
   ```
   👀 `stop_leak.sh` 는 어떤 신호에서 꺼졌는지 찍는다. 교착 상태의 앱은 Ctrl+C 에 해당하는 SIGINT 를 버틴다.
   ```text
   [22:32:13] SIGINT → 18136 18141
   [22:32:18] SIGINT 후에도 살아 있음
   [22:32:18] SIGTERM → 18136 18141
   [22:32:19] SIGTERM 로 종료됨
   ```
   👀 처방 실행은 `result=ALIVE`, `app_log_span_seconds=119` — 끝까지 일했다. → [Issue 03](issues/03-deadlock.md)

8. **표로 모아 Before/After 를 한눈에 본다.**
   ```bash
   # 8) 모든 실행 요약을 마크다운 표로
   bash summarize.sh /var/log/agent-app/b4-2/*.summary
   ```
   👀 실행마다 한 줄씩 나온다. 이 저장소의 14회 결과는 [`logs/summary-table.md`](logs/summary-table.md) 에 있다.
   ```text
   | 실행 | 환경 변수 | 결과 | 앱이 일한 시간(초) | 관측 시간(초) |
   |---|---|---|---:|---:|
   | cpu-after-50 | `MEMORY_LIMIT=512 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false` | ✅ ALIVE(생존) | 148 | 150 |
   | cpu-before-100-a | `MEMORY_LIMIT=512 CPU_MAX_OCCUPY=100 MULTI_THREAD_ENABLE=false` | 💥 DIED(종료) | 27 | 27 |
   ```

9. **끝.** `exit` 로 컨테이너에서 나온다. 다 쓴 컨테이너는 `docker rm -f b4-lab`, 이미지는 `docker rmi ubuntu:24.04` 로 지운다(이 실습의 실제 정리 기록: [`logs/99-cleanup.log`](logs/99-cleanup.log) — 다른 컨테이너는 그대로).

---

## 1. 사전 준비 사항
> 🧒 환자를 진찰대에 눕히기 전에, 병원 규칙(실행 조건 11가지)을 모두 맞췄다.

| 항목 | 조건(원문) | 이 실습의 값 | 근거 |
|---|---|---|---|
| 실행 계정 | root 아닌 일반 사용자 | agent-admin (uid 1001) | 부팅 `[1/6] … Running as service user 'agent-admin'` |
| `AGENT_HOME` | 필수 | `/home/agent-admin/agent-app` | B4-1 `/etc/profile.d/agent-app.sh` |
| `AGENT_PORT` | 15034 | 15034 | 〃 |
| `AGENT_UPLOAD_DIR` | `$AGENT_HOME/upload_files`(존재) | 〃 | B4-1 setup 04 |
| `AGENT_KEY_PATH` | `$AGENT_HOME/api_keys`(존재) | `$AGENT_HOME/api_keys` — 실행 때 덮어씀 | `run_case.sh` 가 `export AGENT_KEY_PATH=$AGENT_HOME/api_keys` |
| `AGENT_LOG_DIR` | 존재 + 쓰기 | `/var/log/agent-app`(agent-core 2770) | `[5/6] … Log directory is writable` |
| `MEMORY_LIMIT` | 50~512 | 128 · 200 · 256 · 512 | 실행마다 지정 |
| `CPU_MAX_OCCUPY` | 10~100 | 100 · 90 · 80 · 50 · 30 | 〃 |
| `MULTI_THREAD_ENABLE` | true/false | true · false | 〃 |
| `secret.key` | `agent_api_key_test` | B4-1 에서 만든 파일 | `[3/6] … Verified 'secret.key' with correct key string.` |
| 네트워크 | 0.0.0.0:15034 바인딩 | B4-1 agent-app 을 먼저 끔 | `setup/10-leak-app.sh`, `[4/6] … Port 15034 is available.` |

부팅 6단계가 모두 `[OK]` 였다. 출처는 [`logs/oom/oom-before-128-a.app.log`](logs/oom/oom-before-128-a.app.log).

```text
[1/6] Checking User Account               [OK]
[2/6] Verifying Environment Variables     [OK]
[3/6] Checking Required Files             [OK]
[4/6] Checking Port Availability          [OK]
[5/6] Verifying Log Permission            [OK]
[6/6] Verifying Mission Environment       [OK]
   ... MEMORY_LIMIT=128MB, CPU_MAX_OCCUPY=50%, MULTI_THREAD_ENABLE=False
All Boot Checks Passed!
Agent READY
```

> [!NOTE]
> **B4-1 앱과 키 경로 규칙이 다르다.** B4-1 의 `agent-app` 은 `AGENT_KEY_PATH=…/api_keys/t_secret.key` 만 받았다.
> 이 `agent-app-leak` 은 원문대로 디렉터리 `…/api_keys` 만 받는다(`Key Path Mismatch. Expected: /home/agent-admin/agent-app/api_keys`).
> 그래서 B4-1 의 profile 값은 그대로 두고, `run_case.sh` 가 실행 때만 바꿔 넣는다.

**관측 방법.** 장애가 수 초~수십 초 만에 일어나 cron(매분)으로는 놓친다. 그래서 [`scripts/run_case.sh`](scripts/run_case.sh) 가 3초마다 `monitor.sh` 와 `ps` 를 돌린다.

```mermaid
flowchart LR
    A["run_case.sh 이름 최대초 변수=값…"] --> B["앞 실험 정리<br/>stop_leak.sh"]
    B --> C["agent-admin 으로 앱 실행<br/>(script = 가상 터미널로 출력 전부 저장)"]
    C --> D{"Agent READY?"}
    D -- "아니오" --> X["부팅 실패 보고 · 정리 · exit 1"]
    D -- "예" --> E["3초마다<br/>monitor.sh + ps"]
    E --> F{"프로세스 있음?"}
    F -- "없음" --> G["DIED + 마지막 관제(ERROR 줄)"]
    F -- "있음" --> H{"최대 초?"}
    H -- "아직" --> E
    H -- "다 됨" --> I["ALIVE"]
    G --> S["요약(.summary): 앱 로그 첫~끝 시각 = 일한 시간"]
    I --> S
```

[`monitor.sh`](monitor.sh) 는 B4-1 판에 **대상 프로세스 하나의 수치**를 더한 것이다(같은 줄 뒤에 붙음).

```text
[2026-10-21 22:19:43] PID:279 CPU:15.2% MEM:53.6% DISK_USED:36% PROC:agent-app-leak P_CPU:0.0% RSS:145.8MB P_MEM:0.23% THREADS:1 STATE:S
```
시스템 MEM% 는 호스트 RAM(62GB) 기준이라 수백 MB 누수로는 거의 안 움직인다. 그래서 프로세스 RSS 를 따로 잰다.

## 2. 메모리 누수 원인 규명 및 리포팅
> 🧒 배가 3초마다 같은 만큼 불러 온다 → 먹은 걸 내보내지 않는다(누수). 위(한도)를 키워 주니 버티다가, 512 에선 스스로 비워 냈다.

📄 **리포트: [issues/01-oom.md](issues/01-oom.md)**

| 실행 | MEMORY_LIMIT | 결과 | 생존 시간 |
|---|---:|---|---:|
| oom-before-128-a / -b | 128 | 💥 SELF-TERMINATED ×2 | 17초 / 17초 |
| oom-before-200-c | 200 | 💥 SELF-TERMINATED | 23초 |
| oom-after-256 | 256 | 💥 SELF-TERMINATED | 32초 |
| **oom-after-512** | **512** | ✅ 생존(Cache Flushed 2회) | 150초 관측 끝까지 |

- `monitor.sh` RSS: 20.8 → 45.8 → … → 145.8MB(3초당 +25MB), 그 뒤 `ERROR: process 'agent-app-leak' is not running`.
- 핵심 로그: `[MemoryGuard] Memory limit exceeded (150MB >= 128MB)` → `>>> [SYSTEM] SELF-TERMINATED (Memory Limit Exceeded) <<<`. 종료 코드 137(=SIGKILL).

## 3. CPU 과점유 분석 및 리포팅
> 🧒 열이 오르는 환자 — 체온(부하)이 50도(%)를 넘는 순간 보호자(Watchdog)가 「그만!」 하고 데려갔다. 상한을 50 이하로 묶자 오르다 쉬다를 반복하며 버텼다.

📄 **리포트: [issues/02-cpu.md](issues/02-cpu.md)**

| 실행 | CPU_MAX_OCCUPY | 결과 | 생존 시간 |
|---|---:|---|---:|
| cpu-before-100-a / -b | 100 | 💥 WATCHDOG SIGTERM ×2 | 27초 / 36초 |
| cpu-before-90-top | 90 | 💥 WATCHDOG SIGTERM | 30초 |
| cpu-before-80-c | 80 | 💥 WATCHDOG SIGTERM | 27초 |
| **cpu-after-50 / cpu-after-30** | **50 / 30** | ✅ 생존(Peak → Cooldown 반복) | 150초 관측 끝까지 |

- **특정 프로세스의 급상승**: 0.1초 간격 측정에서 3.1초마다 0.1초씩 튀는 폭주가 9% → 50% 로 커졌다. 0.5초 `top` 도 2% → 10% 로 올랐다.
  같은 시각 시스템 CPU 는 9~12% 로 평탄했다.
- **오류가 아닌 보호 조치**: `CPU Threshold Violated!` → `WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM)`, 종료 코드 143(=SIGTERM). 네 번 모두 50% 를 처음 넘은 측정에서 끊겼다.

> [!NOTE]
> 이 앱의 「CPU 부하」는 대부분 **앱 스스로 보고하는 값**이다. OS 에서 본 실제 CPU 사용은 짧은 폭주라 1초 평균(`monitor.sh`)에는 거의 0 으로 보인다.
> 그래서 `scripts/cpu_sampler.sh` 로 0.1초 단위를 따로 쟀다. 「관측 창이 길면 짧은 폭주가 숨는다」는 것도 이번 분석의 결과다.

## 4. 교착상태(Deadlock) 진단 및 리포팅
> 🧒 젓가락 두 짝을 두 사람이 한 짝씩 쥐고, 서로 상대 것을 내놓기를 기다린다 — 눈은 뜨고 있는데(PID 생존) 아무것도 못 먹는다.

📄 **리포트: [issues/03-deadlock.md](issues/03-deadlock.md)**

| 확인할 것 | 도구 | 관측 |
|---|---|---|
| PID 존재 | `ps -ef \| grep '[a]gent-app-leak'`, `pstree -p -a` | 부모 18136 → 자식 18141 → 스레드 18307·18308 |
| CPU/MEM 정체 | `ps -L`, `top -H`, `monitor.sh` | 3스레드 모두 `S`, %CPU 0.0, RSS 21.1MB 고정 |
| 진짜 멈춤(폴링 아님) | `/proc/<PID>/task/*/status` | `voluntary_ctxt_switches` 10초간 증가 0 |
| 마지막 로그 | 앱 출력 | `WAITING for [Socket_Pool_B]…` / `WAITING for [Shared_Memory_A]… (Status: BLOCKED)` |
| 신호 반응 | `stop_leak.sh` | SIGINT 무시 → SIGTERM 에 종료 |
| 처방 비교 | `MULTI_THREAD_ENABLE=false` | 120초 동안 87줄 진행, ERROR 0 |

## 4-1. 세 장애를 동시에 만나면 무엇부터 처리하나 — 우선순위

세 장애를 이 저장소에서 실제로 일으키고 돌린 결과다([`logs/summary-table.md`](logs/summary-table.md)). 우선순위는 **영향**(서비스가 죽는가, 살아 남는가) → **확률**(같은 조건에서 다시 나는가) → **운영 비용**(처치에 무엇이 드는가) 순으로 정했다.

| 순위 | 장애 | 영향 | 확률(실측) | 처치와 비용 | 근거 |
|---|---|---|---|---|---|
| **1** | **OOM(메모리 누수)** | **가장 크다. 프로세스가 아예 죽는다.** 요청 전부가 실패한다 | 높다. 한도를 넘긴 조건에서는 5회 중 4회 종료 | 한도를 올리면 바로 멈춘다. 비용은 메모리만큼 | 128·200MB 에서 17~23초 만에 종료, 256MB 에서 32초 만에 종료, 512MB 에서 150초 생존 |
| **2** | **CPU 과점유** | 크다. 프로세스가 감시견에 의해 **죽는다**. 죽기 전까지도 다른 작업이 느려진다 | 높다. 상한을 넘긴 조건에서는 6회 중 4회 종료 | 상한을 50 이하로 두면 된다. 비용은 거의 없다 | 80~100% 조건에서 27~36초 만에 종료, 30·50% 조건에서 148초 생존 |
| **3** | **교착 상태(Deadlock)** | 중간. **프로세스는 살아 있지만 아무 일도 하지 않는다.** 겉으로는 정상처럼 보인다 | 높다. 다중 스레드를 켜면 2회 중 2회 정지 | 다중 스레드를 끄면 된다. 그만큼 처리량이 줄어든다 | `MULTI_THREAD_ENABLE=true` 에서 9초 뒤 정지(관측은 21~27초), `false` 에서 119초 작업 |

**이 순서인 이유**

- **OOM 이 1위**인 까닭은 회복이 안 된다는 것이다. 죽으면 그때까지 하던 일이 사라지고, 다시 살려야 한다.
- **CPU 과점유가 2위**다. 이것도 프로세스가 죽지만 죽기까지 시간이 있고, 상한만 낮추면 예방된다.
- **교착 상태가 3위**다. 프로세스가 죽지 않아 `/health` 같은 단순한 검사에는 「정상」으로 보인다. 그래서 **늦게 발견되는** 위험이 있다. 발견 자체는 CPU 사용률이 0 이고 로그가 멈춘 것으로 한다.

**다른 상황에서는 순위가 바뀔 수 있다** — 사용자가 실시간 응답을 기다리는 서비스라면 「살아 있지만 멈춘」 교착 상태가 OOM 보다 먼저가 될 수 있다. 죽으면 장애 알람이 나지만, 멈추면 아무도 모르기 때문이다.

### 4-2. 다음에 장애를 만나면 — 증거 수집 체크리스트

이번에 기록을 빠뜨려서 다시 실행한 것들이 있다. 다음에는 아래 순서로 증거를 모은다. 템플릿 = [`docs/evidence-template.md`](docs/evidence-template.md).

**실행 전**

- [ ] 날짜·시각(`date`)과 환경 변수 값을 적는다. 나중에 「어떤 조건이었나」를 맞추려고 하지 않는다.
- [ ] `monitor.sh` 가 돌고 있는지, 로그 파일이 어디인지 확인한다.
- [ ] Before 인지 After 인지, 몇 번째 실행인지 파일 이름에 넣는다(`oom-before-128-a`).

**실행 중**

- [ ] 증상이 나타나는 **첫 시각**을 적는다. 관제 로그와 앱 로그의 시각을 맞춘다.
- [ ] 프로세스가 살아 있는 동안 `ps -o pid,rss,pcpu,nlwp -p <PID>` 를 한 번 찍는다.
- [ ] 원본 로그는 **편집하지 않고** 통째로 저장한다. 요약은 따로 만든다.

**실행 후**

- [ ] 종료 코드와 마지막 로그 줄을 적는다(죽었는지, 멈췄는지, 살았는지).
- [ ] 같은 조건으로 **한 번 더** 돌려 재현되는지 본다. 한 번만 나면 원인이라고 말하기 어렵다.
- [ ] 변수를 **하나만** 바꿔 다시 돌리고 결과를 적는다.
- [ ] 리포트는 증상 → 가설 → 검증 → 조치 → 결과 → 재발 방지 순서로 쓴다. 추측과 실측을 구분해 적는다.

## 🎁 보너스 — 스케줄링 알고리즘 추론
📄 **리포트: [issues/bonus-scheduling.md](issues/bonus-scheduling.md)** — ✅ 함

- 두 작업 스레드(Memory 3.0초, Cpu 3.1초 박자)가 끝까지 기다리지 않고 번갈아 진행된다 → **FCFS 아님**.
- 두 스레드 모두 `SCHED_OTHER`(TS), nice 10, 같은 우선순위이고 한쪽이 굶지 않는다 → **우선순위 아님**.
- 계산 스레드의 비자발적 문맥 교환이 10초에 15번 늘었다(시간 조각 회수) → **공평 시분할(라운드 로빈 계열, 리눅스 CFS/EEVDF)**.

## 📝 설명

| 설명할 것 | 답 (이 과제의 실제 예) |
|---|---|
| **메모리 구조와 누수가 시스템 전체에 미치는 영향** | 프로세스 메모리는 코드·데이터·**힙**·스택으로 나뉜다. 실행 중 만든 객체는 힙에 쌓이고, 커널은 처음 쓸 때 물리 페이지를 붙인다(RSS 증가). 해제하지 않으면(누수) RSS 가 시간에 비례해 는다 — 이번엔 3초당 25MB. 혼자 끝나지 않는다. 물리 메모리가 모자라면 커널이 파일 캐시를 버리고 스왑을 쓰며 **모든 프로세스가 느려진다**. 끝내 바닥나면 OOM Killer 가 다른 프로세스(DB 등)까지 죽일 수 있다. 이 앱의 MemoryGuard 는 그 전에 자기만 끝내는 퓨즈다. |
| **특정 프로세스의 CPU 과점유가 지연을 일으키는 원리** | 코어 하나는 한순간에 한 스레드만 돌린다. 스케줄러가 시간 조각으로 번갈아 돌리는데, 한 프로세스가 계속 실행 가능 상태로 CPU 를 쥐면 다른 프로세스는 **런큐에서 기다린다** → 응답 지연. 코어보다 바쁜 스레드가 많으면 load average 가 코어 수를 넘고 대기가 급증한다. 그래서 nice(이 앱은 스스로 10), cgroup quota, Watchdog(이 앱: 50% 초과 시 SIGTERM) 같은 장치를 둔다. 이번 측정에서는 폭주가 0.1초씩이라 1초 평균에 숨었다. 짧은 창으로 봐야 「특정 프로세스」의 급상승이 보인다. |
| **교착상태 개념과 도구로 식별하는 법** | 두 스레드 이상이 서로가 쥔 자원을 기다리며 영원히 멈추는 것. 4조건(상호 배제·점유 대기·비선점·순환 대기)이 모두 성립할 때 생긴다. 식사하는 철학자에서 모두 왼쪽 젓가락을 쥐고 오른쪽을 기다리는 상황이다. 식별: ① `ps -ef` 로 PID 는 있는데 ② `ps -L`/`top -H` 에서 모든 스레드가 `S`·CPU 0, ③ `/proc/<PID>/task/*/status` 의 문맥 교환 횟수가 늘지 않고(바쁜 대기·폴링이 아님), ④ 로그가 `WAITING … BLOCKED` 에서 멈춘다. 헬스체크가 프로세스·포트만 보면 이 상태를 정상으로 오판한다(실제로 monitor.sh 는 [OK]) — 「진행」 지표가 따로 필요하다. |
| **육하원칙으로 장애를 기술하고 Issue 로 소통하기** | 각 리포트 1절 표가 누가·언제·어디서·무엇을·어떻게·왜다. 2절에는 **시각이 붙은 원본 로그**(앱·monitor·ps·top)를 그대로 두었다. 3절은 증거에서 원인으로, 4절은 바꾼 변수 하나와 Before/After 수치(생존 시간)다. 동료가 같은 명령(`run_case.sh …`)으로 재현할 수 있게 조건을 정확히 적었다. 제목은 원문 템플릿 `[Bug] {장애 유형} - {한 줄 요약}` 을 그대로 썼다. GitHub 에 올릴 때는 파일 내용을 그대로 Issue 본문에 붙인다. |

## 📖 용어 사전

| 용어 | 쉬운 말 | 비유 |
|---|---|---|
| 프로세스 · PID | 실행 중인 프로그램 · 그 번호 | 진료 중인 환자 · 환자 번호 |
| 스레드 · LWP | 한 프로세스 안에서 따로 움직이는 일꾼 · 그 번호 | 한 가게의 직원들 |
| 메모리 누수 (Memory Leak) | 다 쓴 메모리를 돌려주지 않아 계속 쌓이는 것 | 먹기만 하고 소화를 못 함 |
| 힙 (Heap) | 실행 중 필요할 때 받아 쓰는 메모리 영역 | 작업대 |
| RSS | 프로세스가 실제로 차지한 물리 메모리 | 실제 몸무게 |
| OOM / OOM Killer | 메모리 부족 / 커널이 프로세스를 골라 죽이는 장치 | 정원 초과 / 강제 퇴장 |
| MemoryGuard | 이 앱의 「한도 넘으면 스스로 종료」 규칙 | 스스로 거는 퓨즈 |
| CPU 과점유 | 한 프로세스가 CPU 를 오래 쥐는 것 | 계산대 하나를 한 손님이 독차지 |
| 런큐 · 지연(Latency) | 실행을 기다리는 줄 · 기다린 시간 | 계산대 줄 · 줄 선 시간 |
| Watchdog | 지켜보다가 선을 넘으면 끊는 감시자 | 보호자·안전요원 |
| 시그널 (SIGINT·SIGTERM·SIGKILL) | 프로세스에 보내는 짧은 신호: Ctrl+C·「정리하고 끝내」·「즉시 끝」 | 「그만!」·「정리해!」·「끌려 나감」 |
| 종료 코드 137·143 | 128 + 신호 번호(9=KILL, 15=TERM) | 어떤 신호로 끝났는지 적힌 쪽지 |
| 교착상태 (Deadlock) | 서로가 쥔 것을 기다리며 영원히 멈춤 | 젓가락 한 짝씩 쥔 두 철학자 |
| 락 (Lock) | 한 번에 한 스레드만 쓰게 하는 자물쇠 | 화장실 잠금 |
| 문맥 교환 (context switch) | CPU 가 한 스레드에서 다른 스레드로 넘어가는 것. 자발적 = 스스로 잠듦, 비자발적 = 빼앗김 | 계산대 교대 |
| 스케줄러 · SCHED_OTHER · nice | 누가 언제 CPU 를 쓸지 정하는 커널 부분 · 리눅스 기본 정책 · 양보 정도(클수록 양보) | 순번 관리자 · 기본 규칙 · 양보 점수 |
| FCFS · RR · Priority | 먼저 온 순서대로 끝까지 · 조금씩 돌아가며 · 급한 것부터 | 은행 번호표 · 돌림 노래 · 응급실 |
| 가상 터미널 (`script`) | 프로그램이 화면에 쓰는 줄 그대로를 파일로 받는 도구 | 녹화기 |

## 🗂 파일 구성과 테스트

```text
B4-2/
├── issues/                 ★ 결과물 — GitHub Issue 형식 리포트
│   ├── 01-oom.md           [Bug] OOM Crash - …
│   ├── 02-cpu.md           [Bug] CPU Latency - …
│   ├── 03-deadlock.md      [Bug] Deadlock - …
│   └── bonus-scheduling.md [Analysis] 스케줄링 알고리즘 추론
├── monitor.sh              B4-1 monitor.sh + 대상 프로세스 수치(P_CPU·RSS·THREADS·STATE)
├── scripts/
│   ├── run_case.sh         한 번 실행·관측·요약(root)
│   ├── stop_leak.sh        SIGINT → SIGTERM → SIGKILL 단계 종료
│   ├── cpu_sampler.sh      0.1초 단위 프로세스 CPU
│   └── summarize.sh        *.summary → 비교 표
├── setup/10-leak-app.sh    B4-1 컨테이너 위 준비(앱 설치·기록 폴더)
├── logs/                   실측 원본: oom/ cpu/ deadlock/ bonus/ + summary-table.md
└── tests/test_b42.py       표준 unittest 18건
```

시험은 가짜 앱으로 돈다. python3 에 이름만 다른 링크를 걸어, 포트를 열고 바쁘거나 쉬게 만든다.

```bash
# 저장소 폴더에서 — 진짜 agent-app-leak 없이 돈다
python3 -m unittest discover -s tests -v
```
확인하는 것: 바쁜/쉬는 프로세스의 P_CPU 차이, RSS·스레드 수, 이름에 `)` 가 든 프로세스 파싱, 죽은 프로세스 ERROR 기록.
그 밖에 0.1초 샘플러, 요약 표(끊긴 요약은 UNKNOWN), 실행기 입력 검증(이름 주입·간격 0 거부)을 본다.
컨테이너 안에서도 ShellCheck 포함 전부 통과했다([`logs/tests-in-container.log`](logs/tests-in-container.log)).

## 🤔 이렇게 해석했다

| 모호한 점 | 이렇게 정했다 |
|---|---|
| 「monitor.sh 로 프로세스 메모리 증가를 관측」 | B4-1 monitor.sh 는 시스템 전체 MEM% 만 기록 → B4-2 판에 대상 프로세스의 RSS·P_CPU·스레드를 같은 줄에 덧붙였다. 주기는 cron(1분) 대신 3초(장애가 수십 초 안에 끝나므로) |
| 원문 표기 `agent-leak-app` | 받은 실행 파일 이름 `agent-app-leak` 을 그대로 쓴다 |
| 2회 이상 Before/After | OOM 5회, CPU 6회, 데드락 3회. Before 를 같은 조건으로 2번 돌려 재현성도 확인 |
| 「CPU 사용률 급상승」 | 앱 보고 부하(5→53%)와 OS 실측(0.1초 폭주 9→50%, 0.5초 top 2→10%)을 함께 제시. 1초 평균 관제에는 거의 안 보인다는 점도 그대로 적었다 |
| 생존 시간 | 앱 출력의 첫 시각 ~ 마지막 시각(감시 주기와 무관). 살아 있으면 관측 끝까지 |
| 바이너리 역공학 금지 | 실행·관찰(ps·top·pstree·/proc·kill)만. `strace`·`gdb`·디컴파일러는 쓰지 않았다(시험이 스크립트 안의 이런 이름을 막는다) |
| 실제 GitHub Issue 등록 | 네 리포트를 Issue 로 올렸다 — [#1 OOM](https://github.com/dicia-jhoh/codyssey-aio-b4-4/issues/1) · [#2 CPU](https://github.com/dicia-jhoh/codyssey-aio-b4-4/issues/2) · [#3 Deadlock](https://github.com/dicia-jhoh/codyssey-aio-b4-4/issues/3) · [#4 보너스](https://github.com/dicia-jhoh/codyssey-aio-b4-4/issues/4). 원본은 `issues/*.md` |
| 컨테이너 재기동 | B4-1 끝에서 `docker stop` → 여기서 `docker start`. systemd 가 없어 UFW 가 꺼진 채 올라와 다시 켰다. `logs/00-env-check.log` 의 `uptime` 은 컨테이너가 아니라 **호스트 커널**의 가동 시간이다(컨테이너는 커널을 함께 쓴다) |
