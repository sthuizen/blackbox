"""End-to-end resource alerts with isolated state and a fake desktop."""
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import tempfile
import time


with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    env = dict(os.environ, XDG_STATE_HOME=tmp, PATH=tmp)
    desktop = root / "notify-send"
    inbox = root / "inbox"
    desktop.write_text('#!/bin/sh\nprintf "%s\\n" "$3" >> "$XDG_STATE_HOME/inbox"\n')
    desktop.chmod(0o700)

    def run(*args, code=0):
        p = subprocess.run(["./blackbox", *args], env=env, capture_output=True,
                           text=True, timeout=12)
        assert p.returncode == code, (args, p.returncode, p.stderr)
        return p.stdout

    assert json.loads(run("--alerts")) == dict(desktop=False, hold=10, cooldown=300)
    assert run("--incidents") == ""
    for args in [("on","0","300"), ("on","1","9"), ("bad",), ("on","1")]:
        run("--alerts", *args, code=2)
    run("--incidents","0",code=2)
    run("--test-alert")
    assert "Test notification" in inbox.read_text() and not run("--incidents")
    inbox.unlink()
    run("--configure","100","1","1")
    run("--alerts","on","1","60")
    run("--record","--count","17")
    assert "RAM" in run("--incidents","5")
    assert len(inbox.read_text().splitlines()) == 1
    assert "at least 1s" in inbox.read_text()
    inbox.unlink()
    assert not json.loads(run("--alerts","off"))["desktop"]
    run("--record","--count","13")
    assert not inbox.exists() and run("--incidents").count("RAM") == 2
    desktop.write_text("#!/bin/sh\nexec /usr/bin/sleep 5\n")
    start = time.monotonic()
    run("--test-alert",code=1)
    assert time.monotonic() - start < 4
    desktop.unlink()
    run("--test-alert",code=1)
    run("--alerts","on")
    run("--record","--count","13")
    assert run("--incidents").count("RAM") == 3
    with sqlite3.connect(root / "blackbox/history.sqlite") as db:
        db.execute("INSERT INTO incidents VALUES (1,'expired')")
        db.commit()
        run("--record","--count","1")
        assert db.execute("SELECT count(*) FROM incidents WHERE stamp=1").fetchone() == (0,)
        now = int(time.time()*1000)
        db.executemany("INSERT INTO incidents VALUES(?,?)", [(now-60000-i, "sample") for i in range(2100)])
        db.commit()
        run("--record","--count","14")
        assert db.execute("SELECT count(*) FROM incidents").fetchone() == (2048,)
        assert len(run("--incidents").splitlines()) == 200
print("Alert settings, sustained detection, desktop delivery, fallback and expiry passed")
