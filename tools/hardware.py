"""Exercise sensor discovery, privacy, bounded history and optional costs."""
import json
import os
from pathlib import Path
import resource
import sqlite3
import statistics
import subprocess
import sys
import tempfile
import time


def run(*args, code=0):
    result = subprocess.run(["./blackbox", *args], capture_output=True, env=env, timeout=15)
    assert result.returncode == code, (args, result.stderr)
    if result.stdout:
        return json.loads(result.stdout)


def cpu():
    usage = resource.getrusage(resource.RUSAGE_CHILDREN)
    return usage.ru_utime + usage.ru_stime


with tempfile.TemporaryDirectory() as tmp:
    env = dict(os.environ, XDG_STATE_HOME=tmp)
    root = Path(tmp) / "blackbox"
    for args in [("--hardware","1"), ("--hardware-history","0"), ("--hardware-history","43201"),
                 ("--gpu-processes","1"), ("--hardware-sample","1")]:
        run(*args, code=2)
    assert run("--hardware-history") == []
    assert run("--gpu-processes") == dict(enabled=False, rows=[])
    assert not root.exists()
    data = run("--hardware")
    assert -1 <= data["thermal"]["fan_rpm"] <= 100000
    b = data["battery"]
    assert -1 <= b["charge_pct"] <= 100
    if b["design"] > 0:
        assert b["health_bp"] == (10000*b["full"] + b["design"]//2)//b["design"]
    if b["state"] != "Discharging":
        assert b["remaining_min"] == -1
    for g in data["gpus"]:
        assert -1 <= g["busy"] <= 100 and -1 <= g["thermal_mask"] <= 7
    run("--hardware-sample")
    assert run("--hardware-history","60")
    db = root / "hardware.sqlite"
    assert root.stat().st_mode & 0o077 == 0
    now = int(time.time()/60)
    with sqlite3.connect(db) as conn:
        conn.execute("DROP TABLE fans")
        conn.commit()
        assert run("--hardware-history","60")[0]["fan_rpm"] == -1
        run("--hardware-sample")
        conn.execute("INSERT INTO fans VALUES (1,7000)")
        conn.execute("INSERT INTO fans VALUES (?,0)",(now-5,))
        conn.execute("INSERT INTO hw VALUES (1,1,1,1,1,1,1,1,1)")
        conn.execute("INSERT INTO hw VALUES (?,?,?,?,?,?,?,?,?)",(now-5,91,9567,57,83,0,1,-1,-1))
        conn.commit()
        run("--hardware-sample")
        assert not conn.execute("SELECT * FROM fans WHERE minute=1").fetchall()
        assert not conn.execute("SELECT * FROM hw WHERE minute=1").fetchall()
        assert conn.execute("PRAGMA integrity_check").fetchone() == ("ok",)
        assert all("name" not in r[1] and "pid" not in r[1] for r in conn.execute("PRAGMA table_info(hw)"))
    assert any(p["fan_rpm"] == 0 and p["throttled"] == 1 and p["charge"] == -1 for p in run("--hardware-history","60"))
    assert max(r["vram_bp"] for r in run("--hardware-history","1440")) >= 9567
    (root / "process-monitor").write_text("on")
    result = run("--gpu-processes")
    assert result["enabled"] and len(result["rows"]) <= 20
    assert all(set(row) == {"pid","name","engine_bp","vram_kib"} and "/" not in row["name"]
               for row in result["rows"])
    print("Hardware readings, archive retention, throttle events and DRM privacy passed")
    if "--measure" in sys.argv:
        for arg in ["--hardware", "--hardware-sample", "--hardware-history", "--gpu-processes"]:
            wall, cost = [], []
            for _ in range(10):
                t, c = time.perf_counter(), cpu()
                run(arg)
                wall.append((time.perf_counter()-t)*1000)
                cost.append((cpu()-c)*1000)
            print(arg, "median wall and CPU ms", round(statistics.median(wall),2), round(statistics.median(cost),2))
