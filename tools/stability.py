"""Synthetic time, outages, recovery and milestone reports."""
import json
import os
from pathlib import Path
import runpy
import sqlite3
import tempfile

with tempfile.TemporaryDirectory() as tmp:
    os.environ["XDG_STATE_HOME"] = tmp
    tracker = runpy.run_path("tools/blackbox-stability")
    folder = tracker["directory"]
    folder.mkdir(parents=True)
    for name, second in [("current", 7), ("previous", 1)]:
        (folder.parent / (name + ".jsonl")).write_text(
            '{"time":"1970-01-01T00:00:0%dZ"}\n{"time":' % second)
    assert tracker["gaps"](0, 10) == [1, 7]
    point = dict.fromkeys(("rss_kib","cpu_pct","raw_bytes","history_bytes",
                           "process_bytes","query_ms"), 1)
    point.update(state="active", restarts=0, samples=1, gap_s=1, invocation="a")
    with sqlite3.connect(":memory:") as db:
        db.execute("CREATE TABLE checks(id INTEGER PRIMARY KEY, data TEXT NOT NULL)")
        for h in (0, 23, 24, 72, 168, 720):
            if h == 23:
                point.update(state="inactive", samples=0)
            if h == 24:
                point.update(state="active", samples=1, invocation="b", restarts=1)
            tracker["save"](db, dict(point, at=h*3600))
            if h < 24:
                assert not list(folder.glob("*.json"))
        for h in tracker["milestones"]:
            report = json.loads((folder / f"{h}h.json").read_text())
            assert report["hours"] == h
            assert report["inactive_checks"] == report["service_changes"] == 1
            assert report["max_systemd_restarts"] == report["empty_checks"] == 1
print("Stability gap, restart and milestone checks passed")

trend = tracker["memory_trend"]
series = [dict(point, at=i*300, rss_kib=8200+i*24) for i in range(73)]
assert trend(series)["status"] == "investigate_growth"
assert trend(series[10:])["status"] == "insufficient_data"
assert trend(series[:25]+series[30:])["status"] == "insufficient_data"
assert trend(series[:-1]+[dict(series[-1], invocation="new")])["status"] == "insufficient_data"
assert trend([dict(r, rss_kib=8400) for r in series])["status"] == "below_growth_threshold"
print("RSS trend, coverage and restart checks passed")

usage = tracker["usage"]
unit = {"InvocationID":"io","CPUUsageNSec":"200000000"}
assert usage(unit, {"mono":1,"invocation":"recorder"}, 11, "io_")[-1] is None
assert usage(unit, {"mono":1,"io_invocation":"io","io_cpu_ns":100000000}, 11, "io_")[-1] == 1.0

with tempfile.TemporaryDirectory() as tmp:
    os.environ["XDG_STATE_HOME"] = tmp
    trial = runpy.run_path("tools/blackbox-stability")
    trial["private_state"]()
    with sqlite3.connect(":memory:") as db:
        db.execute("CREATE TABLE checks(id INTEGER PRIMARY KEY, data TEXT NOT NULL)")
        for i in range(trial["max_checks"]+1):
            trial["save"](db, dict(point, at=i*300))
        assert db.execute("SELECT count(*) FROM checks").fetchone()[0] == trial["max_checks"]
    path = trial["directory"]/"720h.json"
    report = json.loads(path.read_text())
    assert report["hours"] == 720 and report["observations"] == 8641
    assert path.stat().st_mode & 0o777 == 0o600
    (trial["directory"]/"checks.sqlite").symlink_to(path)
    try:
        trial["private_state"]()
    except PermissionError:
        pass
    else:
        raise AssertionError("expected private database check")
print("30-day milestone, bounded retention and private observer state passed")
