"""Exercise the real collector without printing any local process identities."""
import json
import os
from pathlib import Path
import re
import sqlite3
import subprocess
import sys
import tempfile
import time


def run(*args, code=0):
    result = subprocess.run(["./blackbox", *map(str, args)], env=env, capture_output=True)
    assert result.returncode == code, result.stderr
    return result.stdout.strip()


with tempfile.TemporaryDirectory() as tmp:
    env = dict(os.environ, XDG_STATE_HOME=tmp)
    folder = Path(tmp) / "blackbox"
    archive = folder / "processes.sqlite"
    record = ("--record", "--count", 1, "--interval", 100)
    assert run("--process-monitor") == b"off"
    run("--process-monitor", "invalid", code=2)
    run("--processes", 1, 181, code=2)
    run(*record)
    assert json.loads(run("--processes")) == {"cpu": None, "ram": None}
    assert not archive.exists()
    assert run("--process-monitor", "on") == b"on"
    with subprocess.Popen([sys.executable, "-c", "while True: pass", "private-argument"]) as load:
        try:
            time.sleep(.1)
            run("--record", "--count", 1, "--interval", 1000)
        finally:
            load.terminate()
    minute = int(time.time() // 60)
    frames = json.loads(run("--processes", minute-1, 2))
    for key, field in (("cpu", "cpu_bp"), ("ram", "rss_kib")):
        rows = frames[key]["rows"]
        assert 0 < len(rows) <= 5
        assert rows == sorted(rows, key=lambda r: (-r[field], r["pid"]))
        assert all(re.fullmatch(r"[a-zA-Z0-9._+-]{1,64}", r["name"]) for r in rows)
    assert any(r["pid"] == load.pid for r in frames["cpu"]["rows"])
    assert b"private-argument" not in archive.read_bytes()
    assert b'"pid"' not in (folder / "current.jsonl").read_bytes()
    assert run("--process-monitor", "off") == b"off"
    with sqlite3.connect(archive) as db:
        saved = db.execute("SELECT * FROM leaders ORDER BY slot").fetchall()
        db.execute("INSERT INTO leaders VALUES(0,0,0,'[]')")
        db.commit()
        run(*record)
        assert db.execute("SELECT * FROM leaders ORDER BY slot").fetchall() == saved
        db.executemany("INSERT INTO leaders VALUES(?,?,?,'[]')",
                       [(20,90,1),(21,40,1),(22,20,2),(23,80,2)])
        db.commit()
        both = json.loads(run("--processes", 10, 2))
        assert both["cpu"]["stamp"] == 1 and both["ram"]["stamp"] == 2
print("Process collection, privacy, peak selection and pruning passed")
