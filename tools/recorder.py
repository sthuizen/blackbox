"""Blackbox recorder integration tests and optional measurements on Linux."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time


def run(*args, code=0):
    p = subprocess.run(["./blackbox", *args], env=env, capture_output=True,
                       text=True, timeout=5)
    assert p.returncode == code, (args, p.returncode, p.stderr)
    return p.stdout


def recent():
    return [json.loads(s) for s in run("--recorded", "--json", "--count", "240").splitlines()]


def check():
    run("--recorded", code=1)
    assert not folder.exists()
    with subprocess.Popen(["./blackbox", "--record", "--interval", "100"], env=env) as proc:
        try:
            deadline = time.monotonic() + 4
            while not current.exists() or current.stat().st_size == 0:
                assert time.monotonic() < deadline
                time.sleep(0.02)
            assert recent()
            run("--record", "--count", "1", code=3)
        finally:
            proc.kill()
            proc.wait()
    assert folder.stat().st_mode & 0o777 == 0o700
    assert current.stat().st_mode & 0o777 == 0o600
    rows = recent()
    with current.open("ab") as f:
        f.write(b'{"time":"partial')
    assert recent() == rows
    once = ["--record", "--count", "1", "--interval", "100"]
    run(*once)
    assert recent()[:-1] == rows
    assert b"partial" not in current.read_bytes()
    # A full segment ending with a valid record triggers rotation on the next write.
    limit = 8 * 1024 * 1024
    tail = current.read_bytes()
    current.write_bytes(b" " * (limit - len(tail) - 1) + b"\n" + tail)
    previous = folder / "previous.jsonl"
    previous.write_bytes(b"obsolete\n")
    run(*once)
    assert previous.stat().st_size == limit
    assert 0 < current.stat().st_size < 512
    assert recent()[:-2] == rows
    current.unlink()
    assert recent()[:-1] == rows
    # The writer must refuse a symlink instead of truncating its target.
    current.symlink_to(previous)
    run(*once, code=1)
    assert previous.stat().st_size == limit
    current.unlink()
    previous.unlink()
    print("Recorder checks passed")


def measure(ms):
    count = 30000 // ms
    start = time.monotonic()
    with subprocess.Popen(["./blackbox", "--record", "--count", str(count),
                           "--interval", str(ms)], env=env) as proc:
        peak = 0
        while True:
            lines = Path(f"/proc/{proc.pid}/status").read_text().splitlines()
            if any(line.startswith("State:") and "Z (zombie)" in line for line in lines):
                break
            for line in lines:
                if line.startswith("VmHWM:"):
                    peak = max(peak, int(line.split()[1]))
            time.sleep(.05)
        _, status, usage = os.wait4(proc.pid, 0)
        proc.returncode = os.waitstatus_to_exitcode(status)
        assert proc.returncode == 0
    elapsed = time.monotonic() - start
    cpu = usage.ru_utime + usage.ru_stime
    assert len(current.read_text().splitlines()) == count
    assert len(recent()) == min(240, count)
    print(f"{ms} ms: {elapsed:.3f} s, {cpu:.5f} CPU s, {cpu*100/elapsed:.3f}% core,"
          f" {peak} KiB VmHWM, {count} samples, {current.stat().st_size} bytes")
    current.unlink()


with tempfile.TemporaryDirectory() as root:
    env = dict(os.environ, XDG_STATE_HOME=root)
    folder = Path(root) / "blackbox"
    current = folder / "current.jsonl"
    check()
    if "--measure" in sys.argv:
        measure(1000)
        measure(100)
        print("Process tracking enabled")
        run("--process-monitor", "on")
        measure(1000)
        measure(100)
        print("Process archive bytes", (folder / "processes.sqlite").stat().st_size)
