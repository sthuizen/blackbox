"""Synthetic application history checks and optional end-to-end benchmark."""
import json
import os
from pathlib import Path
import sqlite3
import statistics
import subprocess
import sys
import tempfile
import time


def query(*args, code=0):
    p = subprocess.run(["./blackbox", "--explore", *map(str, args)], env=env,
                       capture_output=True, timeout=15)
    assert p.returncode == code, p.stderr
    if not code:
        return json.loads(p.stdout)


def task(name, pid, cpu, rss):
    return dict(name=name, pid=pid, cpu_bp=cpu, rss_kib=rss)


with tempfile.TemporaryDirectory() as tmp:
    env = dict(os.environ, XDG_STATE_HOME=tmp)
    folder = Path(tmp) / "blackbox"
    assert not query(60)["apps"] and not folder.exists()
    for args in [(), (0,), (10081,), (60, -1), (10080, 1), (1, 0, "../bad"),
                 (60, 0, "same", "same"), (60, 0, "unknown")]:
        query(*args, code=2)
    folder.mkdir(mode=0o700)
    now = int(time.time()//60)
    db = sqlite3.connect(folder / "processes.sqlite")
    db.execute("CREATE TABLE leaders(slot INTEGER PRIMARY KEY,score INTEGER,stamp INTEGER,data TEXT)")
    for age in range(2, 34):
        minute = now-age
        rows = [task("app", 1, 120, 800), task("app", 2, 30, 900),
                task(f"demo{age}", 3, -1, 2048), task("unknown", 4, 800, 512)]
        for kind in (0, 1):
            db.execute("INSERT INTO leaders VALUES (?,?,?,?)",
                       (2*minute+kind, 45, minute*60000, json.dumps(rows)))
    db.execute("INSERT INTO leaders VALUES (?,?,?,?)", (2*(now-1), 1, 0, "broken"))
    db.commit()
    data = query(60)
    assert len(data["apps"]) == 24 and data["step"] == 1
    app = data["apps"][0]
    assert app["name"] == "app" and app["seen"] == len(app["points"]) == 32
    assert app["cpu_bp"] == 120 and app["rss_kib"] == 900
    assert all(p["minute"] <= now-2 for p in app["points"])
    assert not query(60, 61)["apps"]
    pinned = query(360, 0, "demo9", "demo8")["apps"]
    assert [p["name"] for p in pinned[:2]] == ["demo9", "demo8"]
    assert pinned[0]["cpu_bp"] == -1 and pinned[0]["seen"] == 1
    assert len(pinned[2]["points"]) < 32
    print("Explorer bounds, gaps, grouping, ranking and comparison passed")
    if "--measure" in sys.argv:
        db.execute("DELETE FROM leaders")
        payload = json.dumps([task(f"app{i}", 11+i, 102+i, 900+i) for i in range(5)])
        db.executemany("INSERT INTO leaders VALUES (?,?,?,?)",
                       ((s, 70, (s//2)*60000, payload) for s in range((now-10079)*2, (now+1)*2)))
        db.commit()
        for minutes in (60, 360, 1440, 10080):
            timings = []
            for _ in range(10):
                t = time.perf_counter()
                result = query(minutes)
                timings.append((time.perf_counter()-t)*1000)
                assert len(result["apps"]) == 5 and len(result["apps"][0]["points"]) <= 180
            print(minutes, "minutes median ms", round(statistics.median(timings), 2))
    db.close()
