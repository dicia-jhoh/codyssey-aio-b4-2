"""B4-2 관측 스크립트 시험 (표준 unittest — 외부 라이브러리 없음).

진짜 agent-app-leak 없이, 이름만 바꾼 `yes`(CPU 를 계속 쓰는 프로세스)와 `sleep`(쉬는 프로세스)으로
monitor.sh 의 프로세스 수치(P_CPU·RSS·THREADS)·cpu_sampler.sh·summarize.sh 를 확인한다.

실행: python3 -m unittest discover -s tests -v      (저장소 루트에서)
"""

from __future__ import annotations

import os
import re
import shutil
import socket
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MONITOR = ROOT / "monitor.sh"
SAMPLER = ROOT / "scripts" / "cpu_sampler.sh"
SUMMARIZE = ROOT / "scripts" / "summarize.sh"
RUN_CASE = ROOT / "scripts" / "run_case.sh"
STOP = ROOT / "scripts" / "stop_leak.sh"
SCRIPTS = [MONITOR, *sorted((ROOT / "scripts").glob("*.sh")), *sorted((ROOT / "setup").glob("*.sh"))]
LINE_RE = re.compile(
    r"^\[\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\] PID:(\d+) CPU:[\d.]+% MEM:[\d.]+% DISK_USED:\d+% "
    r"PROC:(\S+) P_CPU:([\d.]+)% RSS:([\d.]+)MB P_MEM:[\d.]+% THREADS:(\d+) STATE:(\S)$"
)


def write_exec(path: Path, body: str) -> None:
    path.write_text(body)
    path.chmod(0o755)


class Base(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="b4-2-test-"))
        self.addCleanup(shutil.rmtree, self.tmp, ignore_errors=True)
        self.fakebin = self.tmp / "bin"
        self.fakebin.mkdir()
        write_exec(self.fakebin / "sudo", '#!/bin/sh\n[ "$1" = "-n" ] && shift\nexec "$@"\n')
        write_exec(self.fakebin / "ufw", "#!/bin/sh\necho 'Status: active'\n")

    def spawn_app(self, name: str, busy: bool) -> subprocess.Popen:
        """이름이 name 인 가짜 앱 — 포트 하나를 LISTEN 하고(self.port), busy 면 CPU 를 계속 쓴다.

        python3 에 이름만 다른 심볼릭 링크를 걸어 실행하면 프로세스 이름(comm)이 그 링크 이름이 된다.
        """
        exe = self.tmp / name
        exe.symlink_to(shutil.which("python3") or "/usr/bin/python3")
        work = "while True: pass" if busy else "time.sleep(60)"
        code = (
            "import socket,time\n"
            "s=socket.socket(); s.bind(('127.0.0.1',0)); s.listen(1)\n"
            f"print(s.getsockname()[1], flush=True)\n{work}\n"
        )
        proc = subprocess.Popen([str(exe), "-c", code], stdout=subprocess.PIPE, text=True)
        assert proc.stdout is not None
        self.addCleanup(proc.stdout.close)
        self.addCleanup(proc.wait)
        self.addCleanup(proc.kill)
        self.port = int(proc.stdout.readline())
        time.sleep(0.2)
        return proc

    def open_port(self) -> int:
        sock = socket.socket()
        sock.bind(("127.0.0.1", 0))
        sock.listen(1)
        self.addCleanup(sock.close)
        return sock.getsockname()[1]

    def env(self, **extra: str) -> dict[str, str]:
        env = dict(os.environ)
        env.update(
            PATH=f"{self.fakebin}:{env['PATH']}",
            AGENT_HOME=str(self.tmp),
            AGENT_LOG_DIR=str(self.tmp / "log"),
            WARN_CPU="1000",
            WARN_MEM="1000",
            WARN_DISK="1000",
        )
        env.update(extra)
        return env

    def run_sh(self, script: Path, *args: str, timeout: int = 60, **env: str) -> subprocess.CompletedProcess:
        return subprocess.run(
            ["bash", str(script), *args], env=self.env(**env), capture_output=True, text=True, timeout=timeout
        )


class TestSyntax(unittest.TestCase):
    def test_bash_syntax(self) -> None:
        for s in SCRIPTS:
            with self.subTest(script=s.name):
                r = subprocess.run(["bash", "-n", str(s)], capture_output=True, text=True)
                self.assertEqual(r.returncode, 0, r.stderr)

    @unittest.skipUnless(shutil.which("shellcheck"), "shellcheck 없음")
    def test_shellcheck_clean(self) -> None:
        r = subprocess.run(["shellcheck", *map(str, SCRIPTS)], capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stdout)

    def test_observation_scripts_are_bash_only(self) -> None:
        # 관찰 도구는 리눅스 표준 명령 + Bash 만(원문 제약) — 디컴파일러·디버거·다른 언어를 부르지 않는다
        for s in SCRIPTS:
            with self.subTest(script=s.name):
                text = s.read_text()
                self.assertTrue(text.startswith("#!/usr/bin/env bash"))
                self.assertNotRegex(text, r"\b(python3?|perl|gdb|strace|ltrace|objdump|pyinstxtractor|uncompyle|decompyle)\b")


class TestMonitorProcess(Base):
    def test_busy_process_shows_high_p_cpu(self) -> None:
        app = self.spawn_app("agent-busy", busy=True)
        r = self.run_sh(MONITOR, APP_PROC="agent-busy", AGENT_PORT=str(self.port))
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn(f"[PROCESS MONITORING] agent-busy (PID {app.pid})", r.stdout)
        line = (self.tmp / "log" / "monitor.log").read_text().splitlines()[0]
        m = LINE_RE.match(line)
        self.assertIsNotNone(m, line)
        assert m
        self.assertEqual(int(m.group(1)), app.pid)
        self.assertEqual(m.group(2), "agent-busy")
        self.assertGreater(float(m.group(3)), 50.0)  # 빈 while 루프는 코어 하나를 거의 다 쓴다
        self.assertGreater(float(m.group(4)), 0.0)
        self.assertEqual(m.group(5), "1")

    def test_idle_process_shows_low_p_cpu(self) -> None:
        self.spawn_app("agent-idle", busy=False)
        self.run_sh(MONITOR, APP_PROC="agent-idle", AGENT_PORT=str(self.port))
        m = LINE_RE.match((self.tmp / "log" / "monitor.log").read_text().splitlines()[0])
        assert m
        self.assertLess(float(m.group(3)), 5.0)
        self.assertEqual(m.group(6), "S")

    def test_dead_process_logs_error_and_exits_1(self) -> None:
        r = self.run_sh(MONITOR, APP_PROC="no-such-app", AGENT_PORT=str(self.open_port()))
        self.assertEqual(r.returncode, 1)
        self.assertIn("ERROR: process 'no-such-app' is not running", (self.tmp / "log" / "monitor.log").read_text())

    def test_paren_in_process_name_is_parsed(self) -> None:
        # OCR 1회차 반려 근거: /proc/<PID>/stat 의 이름 칸에 ')' 가 있어도 '마지막 ") "' 뒤부터 세면 맞다
        # (공백까지 든 이름은 ps -C 로 고를 수 없어 관제 대상이 될 수 없다)
        self.spawn_app("agent)x", busy=True)
        self.run_sh(MONITOR, APP_PROC="agent)x", AGENT_PORT=str(self.port))
        line = (self.tmp / "log" / "monitor.log").read_text().splitlines()[0]
        p_cpu = float(re.search(r"P_CPU:([\d.]+)%", line).group(1))  # type: ignore[union-attr]
        self.assertGreater(p_cpu, 50.0, line)

    def test_default_target_is_leak_app(self) -> None:
        self.assertIn('APP_PROC="${APP_PROC:-agent-app-leak}"', MONITOR.read_text())


class TestCpuSampler(Base):
    def test_sampler_sees_busy_and_stops_when_process_ends(self) -> None:
        app = self.spawn_app("agent-busy2", busy=True)
        killer = subprocess.Popen(["bash", "-c", f"sleep 1.5; kill {app.pid}"])
        self.addCleanup(killer.wait)
        r = self.run_sh(SAMPLER, "0.2", "agent-busy2", "20", timeout=30)
        self.assertEqual(r.returncode, 0, r.stderr)
        values = [float(x) for x in re.findall(r"^\d\d:\d\d:\d\d\.\d{3}\s+([\d.]+)%$", r.stdout, re.M)]
        self.assertGreaterEqual(len(values), 3)
        self.assertGreater(max(values), 50.0)
        self.assertIn("# end", r.stdout)

    def test_sampler_rejects_bad_step(self) -> None:
        # OCR 1회차 재현: 간격 0 이면 쉬지 않고 돌아 코어를 태웠다
        for step in ("0", "-1", "abc"):
            with self.subTest(step=step):
                r = self.run_sh(SAMPLER, step, "agent-x", "1")
                self.assertEqual(r.returncode, 2)
                self.assertIn("간격은 0.01 이상", r.stderr)

    def test_sampler_without_process_fails(self) -> None:
        r = self.run_sh(SAMPLER, "0.1", "no-such-app", "1", timeout=30)
        self.assertEqual(r.returncode, 1)


SUMMARY_DIED = """name=oom-128-a
env=MEMORY_LIMIT=128 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false
start=2026-10-21 22:13:48
end=2026-10-21 22:14:06
result=DIED
wall_seconds=18
app_log_first=2026-10-21 22:13:48
app_log_last=2026-10-21 22:14:05
app_log_span_seconds=17
"""
SUMMARY_ALIVE = SUMMARY_DIED.replace("oom-128-a", "oom-512").replace("=128", "=512").replace(
    "result=DIED", "result=ALIVE"
).replace("wall_seconds=18", "wall_seconds=180").replace("app_log_span_seconds=17", "app_log_span_seconds=179")


class TestSummarize(Base):
    def test_table(self) -> None:
        a, b = self.tmp / "a.summary", self.tmp / "b.summary"
        a.write_text(SUMMARY_DIED)
        b.write_text(SUMMARY_ALIVE)
        r = self.run_sh(SUMMARIZE, str(a), str(b))
        self.assertEqual(r.returncode, 0, r.stderr)
        rows = r.stdout.splitlines()
        self.assertEqual(rows[0], "| 실행 | 환경 변수 | 결과 | 앱이 일한 시간(초) | 관측 시간(초) |")
        self.assertEqual(
            rows[2],
            "| oom-128-a | `MEMORY_LIMIT=128 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false` | 💥 DIED(종료) | 17 | 18 |",
        )
        self.assertIn("| oom-512 |", rows[3])
        self.assertIn("✅ ALIVE(생존) | 179 | 180 |", rows[3])

    def test_partial_summary_is_unknown_not_alive(self) -> None:
        # OCR 1회차 재현: result 줄이 없는(끊긴) 요약이 ALIVE 로 표시되던 것
        f = self.tmp / "partial.summary"
        f.write_text("name=cut\nenv=X=1\n")
        r = self.run_sh(SUMMARIZE, str(f))
        self.assertIn("❓ UNKNOWN(요약 불완전)", r.stdout)
        self.assertNotIn("ALIVE", r.stdout)

    def test_errors(self) -> None:
        self.assertEqual(self.run_sh(SUMMARIZE).returncode, 2)
        self.assertEqual(self.run_sh(SUMMARIZE, str(self.tmp / "none")).returncode, 1)


class TestRunnerGuards(Base):
    @unittest.skipIf(os.geteuid() == 0, "root 가 아닐 때의 거부를 본다")
    def test_run_case_requires_root(self) -> None:
        r = self.run_sh(RUN_CASE, "x", "10")
        self.assertEqual(r.returncode, 1)
        self.assertIn("root 로 실행한다", r.stderr)

    def test_run_case_rejects_unsafe_name_and_interval(self) -> None:
        # OCR 1회차 재현: 이름에 따옴표를 넣으면 agent-admin 셸에서 명령이 실행됐다(컨테이너 실측)
        for name in ("x';touch /tmp/pwned;'", "../etc", "a b"):
            with self.subTest(name=name):
                r = self.run_sh(RUN_CASE, name, "10")
                self.assertEqual(r.returncode, 2)
                self.assertIn("이름은 영문·숫자", r.stderr)
        # OCR 2회차 재현: `/.`·`//` 는 / 로 풀려 root 가 / 를 chown 할 뻔했다 → 정해 둔 폴더 아래 정규화 경로만
        for out in ("/tmp/a b", "/.", "//", "/tmp/x", "/var/log/agent-app", "/var/log/agent-app/../x"):
            with self.subTest(out=out):
                r = self.run_sh(RUN_CASE, "ok", "10", OUT_DIR=out)
                self.assertEqual(r.returncode, 2, r.stderr)
        r = self.run_sh(RUN_CASE, "ok", "0")  # 최대 0초는 관측 없이 ALIVE 로 끝나므로 거부
        self.assertEqual(r.returncode, 2)
        for interval in ("0", "-3", "x"):
            with self.subTest(interval=interval):
                r = self.run_sh(RUN_CASE, "ok", "10", INTERVAL=interval)
                self.assertEqual(r.returncode, 2)
        r = self.run_sh(RUN_CASE, "ok", "10", "bad var=1")
        self.assertEqual(r.returncode, 2)

    def test_run_case_requires_args(self) -> None:
        self.assertNotEqual(self.run_sh(RUN_CASE).returncode, 0)

    def test_stop_without_app_is_noop(self) -> None:
        r = self.run_sh(STOP)
        self.assertEqual(r.returncode, 0)
        self.assertIn("실행 중인 agent-app(-leak) 없음", r.stdout)


if __name__ == "__main__":
    unittest.main()
