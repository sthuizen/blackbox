"""Bounded Linux stress run. All recorder output stays under a disposable XDG root."""
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import sqlite3
import statistics
import subprocess
import sys
import tempfile
import time

long_run = "--extended" in sys.argv
workers, seconds = (8, 30) if long_run else (3, 5)


def run(*args):
    started = time.monotonic()
    p = subprocess.run(["./blackbox", *map(str, args)], capture_output=True, env=env, timeout=15)
    assert p.returncode == 0, (args, p.returncode, p.stderr[:200])
    return p.stdout, (time.monotonic()-started)*1000


def client(i):
    timings = []
    while time.monotonic() < end:
        args = queries[i % len(queries)]
        out, duration = run(*args)
        d = json.loads(out)
        if args[0] == "--timeline":
            assert 1 <= len(d) <= 241
            assert all(a["minute"] < b["minute"] for a, b in zip(d, d[1:]))
        elif args[0] == "--replay":
            assert d["recorded"] == 121
        elif args[0] == "--anomalies":
            assert d["recorded"] >= 1439 and len(d["events"]) <= 200
        elif args[0] == "--export":
            assert d["schema"] == 1 and 1400 <= len(d["rows"]) <= 1440
        timings.append((args[0], duration))
        i += 1
        time.sleep(.035)
    return timings


with tempfile.TemporaryDirectory() as tmp:
    env = dict(os.environ, XDG_STATE_HOME=tmp)
    state = Path(tmp)/"blackbox"
    run("--configure", 100, 30, 90)
    run("--record", "--count", 1)
    m = int(time.time()//60)
    dbfile = state/"history.sqlite"
    with sqlite3.connect(dbfile) as db:
        db.executemany("INSERT OR REPLACE INTO peaks VALUES(?,?,?,?,?,?,?,?,?,?)",
                       ((m-i, i % 101, 45, 100, 0, 1100, 0, -1, 51, -1) for i in range(43200)))
    queries = [("--timeline", 1440), ("--replay", m-120, 60),
               ("--anomalies", 1440), ("--export", "json", 43200)]
    writer = subprocess.Popen(["./blackbox", "--record", "--count", str(seconds*10)],
                              env=env, stderr=subprocess.PIPE)
    try:
        end = time.monotonic()+seconds
        with ThreadPoolExecutor(max_workers=workers) as pool:
            runs = list(pool.map(client, range(workers)))
        _, err = writer.communicate(timeout=15)
        assert writer.returncode == 0 and not err, (writer.returncode, err[:200])
    finally:
        if writer.poll() is None:
            writer.kill()
            writer.wait()
    records = [json.loads(s) for s in (state/"current.jsonl").read_text().splitlines()]
    assert len(records) == 1 + seconds*10
    with sqlite3.connect(dbfile) as db:
        assert db.execute("PRAGMA integrity_check").fetchone() == ("ok",)
        assert 43195 <= db.execute("SELECT count(*) FROM peaks").fetchone()[0] <= 43200
    print(workers, "readers,", seconds, "seconds,", len(records)-1, "writer samples,",
          sum(map(len, runs)), "completed queries, SQLite integrity passed")
    for cmd, *_ in queries:
        values = sorted(ms for rows in runs for name, ms in rows if name == cmd)
        assert values
        print(cmd, len(values), "median", round(statistics.median(values), 2),
              "p95", round(values[(95*len(values)-1)//100], 2), "ms")
