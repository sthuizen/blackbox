"""End-to-end history checks using only temporary synthetic state."""
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import tempfile
import time

with tempfile.TemporaryDirectory() as tmp:
    env = dict(os.environ, XDG_STATE_HOME=tmp)
    root = Path(tmp) / "blackbox"

    def run(*args, code=0):
        p = subprocess.run(["./blackbox", *args], env=env, capture_output=True,
                           text=True, timeout=15)
        assert p.returncode == code, (args, p.returncode, p.stderr)
        return p.stdout

    assert json.loads(run("--settings")) == dict(interval=1000, days=7, threshold=90)
    run("--configure", "50", "10", "90", code=2)
    run("--timeline", "0", code=2)
    run("--timeline", "60", code=1)
    assert not root.exists()
    run("--configure", "100", "30", "75")
    assert json.loads(run("--settings")) == dict(interval=100, days=30, threshold=75)
    run("--record", "--count", "2")
    first = json.loads((root / "current.jsonl").read_text().splitlines()[0])
    assert 90 <= first["elapsed_ms"] < 1000
    assert json.loads(run("--timeline", "5"))
    db = root / "history.sqlite"
    minute = int(time.time() // 60)
    with sqlite3.connect(db) as connection:
        connection.execute("DELETE FROM peaks")
        connection.executemany("INSERT INTO peaks VALUES(?,?,?,?,?,?,?,?,?,?)",
            ((minute-i, 80 if i == 10 else 8, 40, 0, 0, 1000, 0, -1, 50, -1)
             for i in range(43200)))
    connection.close()
    rows = json.loads(run("--timeline", "43200"))
    assert len(rows) <= 241 and max(p["cpu"] for p in rows) == 80
    assert rows == sorted(rows, key=lambda p: p["minute"])
    assert "CPU 80%" in run("--report", "60")
    assert "CPU 80%" not in run("--report", "60", "60")
    run("--configure", "100", "1", "90")
    run("--record", "--count", "1")
    with sqlite3.connect(db) as connection:
        assert connection.execute("PRAGMA integrity_check").fetchone() == ("ok",)
        assert connection.execute("SELECT count(*) FROM peaks").fetchone()[0] <= 1440
    connection.close()
    assert "CPU 80%" not in run("--report", "60")
    print("Archive, settings, incident and retention checks passed")
