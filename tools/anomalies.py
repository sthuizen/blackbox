"""Exercise the compiled anomaly detector with disposable local history."""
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
    p = subprocess.run(["./blackbox", "--anomalies", *map(str, args)], env=env,
                       capture_output=True, timeout=10)
    assert p.returncode == code, (p.returncode, p.stderr)
    if not code:
        return json.loads(p.stdout)


def cpu():
    r = resource.getrusage(resource.RUSAGE_CHILDREN)
    return r.ru_utime + r.ru_stime


with tempfile.TemporaryDirectory() as tmp:
    env = dict(os.environ, XDG_STATE_HOME=tmp)
    root = Path(tmp) / "blackbox"
    assert run()["recorded"] == 0 and not root.exists()
    for args in [(0,), (1441,), (60, -1), (60, 43141), (60, 0, 0)]:
        run(*args, code=2)
    root.mkdir(mode=0o700)
    db = root / "history.sqlite"
    with sqlite3.connect(db) as c:
        c.execute("CREATE TABLE peaks(minute INTEGER PRIMARY KEY,cpu,ram,rx,tx,rd,wr,gpu,temp,power)")
        for _ in range(2):
            now = int(time.time() // 60)
            start = now - 120
            c.execute("DELETE FROM peaks")
            # A 60-minute review one hour ago. Both earlier and later outliers
            # outside its reference and review intervals must be ignored.
            c.executemany("INSERT INTO peaks VALUES(?,?,?,?,?,?,?,?,?,?)",
                          ((m, 99 if m < start-1440 or m >= start+60 else
                            85 if m in (start, start+1, start+3) else 20,
                            50 if m % 2 else 54, 0, 0, 0, 0, -1, 50 if m % 10 else 75, -1)
                           for m in range(start-1441, now+1)))
            c.commit()
            r = run(60, 60)
            if r["first"] == start:
                break
        b = {v["metric"]: v for v in r["baselines"]}
        assert b["cpu"]["samples"] == 1440 and b["cpu"]["flagged"] == 3
        assert b["ram"]["median"] == 52 and b["ram"]["mad"] == 2 and b["ram"]["threshold"] == 64
        assert b["temp"]["threshold"] == 76 and b["gpu"]["threshold"] == -1
        assert r["total"] == 2 and r["events"][1]["last"] == start+1
        assert r["events"][0]["minute"] == start+3
        c.execute("DELETE FROM peaks")
        c.executemany("INSERT INTO peaks VALUES(?,?,?,?,?,?,?,?,?,?)",
                      ((m, 99 if now-1440 <= m < now and m % 2 else 10, 45, 0, 0, 0, 0, 50, 60, 5000)
                       for m in range(now-2881, now+1)))
        c.commit()
        full = run(1440)
        assert full["total"] >= 719 and len(full["events"]) == 200
        assert full["events"][0]["minute"] > full["events"][-1]["minute"]
        assert c.execute("PRAGMA integrity_check").fetchone()[0] == "ok"
    print("Anomaly isolation, robust thresholds, sparse sensors, grouping and bounds passed")
    if "--measure" in sys.argv:
        for span in (60, 1440):
            wall, cost = [], []
            for _ in range(10):
                t, start_cpu = time.perf_counter(), cpu()
                run(span)
                wall.append((time.perf_counter() - t)*1000)
                cost.append((cpu() - start_cpu)*1000)
            print(span, "minutes", round(statistics.median(wall), 2), "ms wall",
                  round(statistics.median(cost), 2), "ms CPU")
