"""Exercise the one-second sampler without modifying installed services."""
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import tempfile
import time


def run(*args, code=0):
    p = subprocess.run(["./blackbox", *map(str, args)], env=env, capture_output=True, timeout=10)
    assert p.returncode == code, (args, p.returncode, p.stderr)
    return json.loads(p.stdout) if p.stdout and not code else None


with tempfile.TemporaryDirectory() as tmp:
    env = dict(os.environ, XDG_STATE_HOME=tmp)
    root = Path(tmp)/"blackbox"
    assert run("--captures") == [] and not root.exists()
    run("--capture-record", 0, code=2)
    run("--capture", "bad", code=2)
    run("--capture-now", code=1)
    worker = subprocess.Popen(["./blackbox", "--capture-record", "9"], env=env)
    try:
        time.sleep(2.2)
        run("--capture-record", 1, code=3)
        archive = root/"captures.sqlite"
        assert archive.stat().st_mode & 0o777 == 0o600
        with sqlite3.connect(archive) as db:
            assert db.execute("SELECT count(*) FROM samples").fetchone()[0] == 0
        manual = run("--capture-now")
        # Only this disposable recorder has a low threshold. No notification.
        run("--configure", 100, 7, 1)
        run("--alerts", "off", 1, 60)
        run("--record", "--count", 17)
        with sqlite3.connect(root/"history.sqlite") as db:
            triggers = db.execute("SELECT stamp/1000, message FROM incidents ORDER BY stamp").fetchall()
            assert any("RAM" in msg for _, msg in triggers)
            stamp = triggers[0][0]
            db.execute("UPDATE incidents SET message='private'")
        assert worker.wait(timeout=12) == 0
    finally:
        if worker.poll() is None:
            worker.terminate()
            worker.wait()
    run("--capture-now", code=1)
    assert run("--captures") == [{"stamp": t, "manual": 0} for t in sorted(
        {s for s, _ in triggers}, reverse=True)] + [{"stamp": manual, "manual": 1}]
    r = run("--capture", stamp)
    times = [p["second"] for p in r["samples"]]
    assert r["focus"] == stamp and min(times) < stamp < max(times)
    assert times == sorted(set(times)) and all(abs(t-stamp) <= 60 for t in times)
    assert "private" not in str(r) and "pid" not in str(r)
    assert run("--capture", manual)["manual"] == 1
    assert run("--capture", stamp+100, code=1) is None
    with sqlite3.connect(archive) as db:
        assert db.execute("SELECT count(*) FROM samples").fetchone()[0] == len(times)
        db.executemany("INSERT INTO marks VALUES(?,1)", ((stamp-1000-i,) for i in range(200)))
        db.execute("INSERT INTO marks VALUES(1,0)")
        db.execute("INSERT INTO samples VALUES(1,0,0,0,0,0,0,0,0,0)")
        db.execute("INSERT INTO samples VALUES(?,0,0,0,0,0,0,0,0,0)", (stamp-500,))
        db.commit()
        run("--capture-record", 1)
        assert db.execute("SELECT count(*) FROM marks").fetchone()[0] == 128
        assert db.execute("SELECT min(second) FROM samples").fetchone()[0] == min(times)
        assert db.execute("PRAGMA integrity_check").fetchone()[0] == "ok"
    print("Capture trigger, pre-roll, overlap, restart, permissions, pruning and bounds passed")
