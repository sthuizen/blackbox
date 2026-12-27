"""Linux PTY smoke checks. Add --measure for baseline and contention runs."""
import os
from pathlib import Path
import pty
import select
from statistics import median
import subprocess
import sys
import termios
from time import monotonic


def exercise(ms, seconds=0, loaded=False):
    master, slave = pty.openpty()
    termios.tcsetwinsize(slave, (24, 90))
    before = termios.tcgetattr(slave)
    start = monotonic()
    proc = subprocess.Popen(
        ["./blackbox", "--dashboard", "--interval", str(ms)],
        stdin=slave, stdout=slave, stderr=slave,
        env=dict(os.environ, TERM="xterm-256color", COLORTERM="truecolor"),
    )
    burner = None

    def expect(token, key=b""):
        t = monotonic()
        if key:
            os.write(master, key)
        buf = bytearray()
        while token not in buf:
            if monotonic() - t > 4 or proc.poll() is not None:
                raise RuntimeError(f"Missing {token!r}, last bytes {buf[-100:]!r}")
            if select.select([master], [], [], 0.1)[0]:
                buf.extend(os.read(master, 65536))
        return (monotonic() - t) * 1000

    try:
        expect(b"BLACKBOX")
        first = (monotonic() - start) * 1000
        if ms >= 500:
            expect(b"WRITE")
        if seconds:
            peak = 0
            while monotonic() - start < seconds:
                if select.select([master], [], [], 0.1)[0]:
                    os.read(master, 65536)
                for line in Path(f"/proc/{proc.pid}/status").read_text().splitlines():
                    if line.startswith("VmHWM:"):
                        peak = max(peak, int(line.split()[1]))
            print(f"{ms} ms interval, first frame {first:.2f} ms, VmHWM {peak} KiB")
        else:
            expect(b"PAUSED", b" ")
            expect(b"LIVE", b" ")
            expect(b"KEYBOARD", b"?")
            expect(b"LIVE", b"?")
            if loaded:
                core = {min(os.sched_getaffinity(0))}
                os.sched_setaffinity(proc.pid, core)
                burner = subprocess.Popen([sys.executable, "-c", "while True: pass"])
                os.sched_setaffinity(burner.pid, core)
                # Warm up the contending process.
                select.select([], [], [], 0.2)
            times = []
            for _ in range(20):
                times.append(expect(b"PAUSED", b" "))
                times.append(expect(b"LIVE", b" "))
            print(f"loaded={loaded} 40 key-to-PTY responses: median {median(times):.3f} ms,"
                  f" max {max(times):.3f} ms")
        os.write(master, b"q")
        if not select.select([master], [], [], 3)[0]:
            raise RuntimeError("No terminal cleanup")
        output = bytearray()
        deadline = monotonic() + 3
        while b"\x1b[?1049l" not in output and monotonic() < deadline:
            if select.select([master], [], [], 0.1)[0]:
                output.extend(os.read(master, 65536))
        assert b"\x1b[?1049l" in output
        _, status, usage = os.wait4(proc.pid, 0)
        proc.returncode = os.waitstatus_to_exitcode(status)
        assert proc.returncode == 0
        assert termios.tcgetattr(slave) == before
        if seconds:
            wall = monotonic() - start
            cpu = usage.ru_utime + usage.ru_stime
            print(f"{wall:.3f} s wall, {cpu:.5f} s CPU, {100*cpu/wall:.3f}% of one core")
    finally:
        if burner:
            burner.kill()
            burner.wait()
        if proc.poll() is None:
            proc.kill()
            proc.wait()
        os.close(master)
        os.close(slave)


if __name__ == "__main__":
    exercise(500)
    if "--measure" in sys.argv:
        exercise(500, loaded=True)
        exercise(1000, seconds=30)
        exercise(100, seconds=30)
