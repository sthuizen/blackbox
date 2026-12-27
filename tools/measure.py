"""Run from the project root on Linux with Python 3 and Blood on PATH."""
import os
from pathlib import Path
import subprocess
import time

def timed(*cmd):
    start = time.perf_counter()
    subprocess.run(cmd, check=True)
    print(" ".join(cmd), f"{time.perf_counter() - start:.3f} s", flush=True)

for action in ("test", "test", "check", "lint"):
    timed("blood", action)
for _ in range(2):
    timed("blood", "build", "--release", "-o", "blackbox")
print("Executable bytes", os.stat("blackbox").st_size, flush=True)

# A separate child usage record keeps compiler RSS out of the monitor result.
for mode in ([], ["--json"]):
    start = time.perf_counter()
    with subprocess.Popen(["./blackbox", "--count", "30", *mode],
                          stdout=subprocess.DEVNULL) as proc:
        # wait4 peak RSS can include the Python fork before exec. Read the
        # post-exec high-water mark instead, until the process becomes a zombie.
        peak = 0
        while True:
            lines = Path(f"/proc/{proc.pid}/status").read_text().splitlines()
            if any(line.startswith("State:") and "Z (zombie)" in line for line in lines):
                break
            for line in lines:
                if line.startswith("VmHWM:"):
                    peak = max(peak, int(line.split()[1]))
            time.sleep(0.1)
        _, status, usage = os.wait4(proc.pid, 0)
        proc.returncode = os.waitstatus_to_exitcode(status)
        if proc.returncode:
            raise SystemExit(proc.returncode)
    wall = time.perf_counter() - start
    cpu = usage.ru_utime + usage.ru_stime
    print(mode or ["text"], f"{wall:.3f} s wall, {cpu:.5f} s CPU,",
          f"{100 * cpu / wall:.3f}% of one core, {peak} KiB sampled VmHWM",
          flush=True)
