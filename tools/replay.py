"""Bounded replay checks with synthetic archive markers and missing minutes."""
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


def replay(*args, code=0):
    p = subprocess.run(["./blackbox", "--replay", *map(str, args)], env=env,
                       capture_output=True, timeout=10)
    assert p.returncode == code, (args, p.returncode, p.stderr)
    if not code:
        assert b"private" not in p.stdout
        return json.loads(p.stdout)


def cpu():
    r = resource.getrusage(resource.RUSAGE_CHILDREN)
    return r.ru_utime + r.ru_stime


with tempfile.TemporaryDirectory() as tmp:
    env = dict(os.environ, XDG_STATE_HOME=tmp)
    root = Path(tmp) / "blackbox"
    m = int(time.time()//60)-240
    for args in [(), (0,), (m+500,), (m, 0), (m, 121), (m, 1, "unknown"),
                 (m, 1, "cpu", 181), (m, 1, "cpu", 1, 1)]:
        replay(*args, code=2)
    replay(m, code=1)
    assert not root.exists()
    root.mkdir(mode=0o700)
    with sqlite3.connect(root/"history.sqlite") as c:
        c.execute("CREATE TABLE peaks(minute INTEGER PRIMARY KEY,cpu,ram,rx,tx,rd,wr,gpu,temp,power)")
        c.executemany("INSERT INTO peaks VALUES(?,?,?,?,?,?,?,?,?,?)",
                      ((m+i, 99 if i in (-2, 3) else 10, 77 if i == 5 else 40,
                        0, 100, 0, 0, -1, 56, -1) for i in range(-180, 181) if i != -1))
        c.commit()
        r = replay(m)
        assert r["markers"] == [] and r["focus"] == m and r["recorded"] == 20
        assert r["frames"][9] is None and r["frames"][10]["rx"] == 0
        c.execute("CREATE TABLE incidents(stamp INTEGER PRIMARY KEY,message TEXT)")
        c.executemany("INSERT INTO incidents VALUES(?, 'private')",
                      ((m*60000+i,) for i in (-120001, -120000, 200, 300, 179999, 180000)))
        c.commit()
        assert replay(m, 2)["markers"] == [m-2, m, m+2]
        assert replay(m, 10, "cpu", 6)["focus"] == m+3
        assert replay(m, 10, "ram", 6)["focus"] == m+5
        assert replay(m, 10, "gpu", 6)["focus"] == m
        assert replay(m-500)["recorded"] == 0
        assert len(replay(m, 120)["frames"]) == 241
        assert c.execute("PRAGMA integrity_check").fetchone() == ("ok",)
    print("Replay alignment, marker boundaries, missing history and input bounds passed")
    if "--measure" in sys.argv:
        for radius in (10, 120):
            wall, cost = [], []
            for _ in range(20):
                t, c = time.perf_counter(), cpu()
                replay(m, radius)
                wall.append((time.perf_counter()-t)*1000)
                cost.append((cpu()-c)*1000)
            print(2*radius+1, "frames", round(statistics.median(wall), 2), "ms wall",
                  round(statistics.median(cost), 2), "ms CPU")
