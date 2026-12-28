"""Exercise recovery and private file handling inside disposable Linux state."""
import json
import os
from pathlib import Path
import resource
import signal
import sqlite3
import subprocess
import tempfile
import time


def run(*args, code=0, **kw):
    p = subprocess.run(["./blackbox", *map(str, args)], env=env, capture_output=True,
                       timeout=8, **kw)
    assert p.returncode == code, (args, p.returncode, p.stderr[:200])
    return p


def limit_writes():
    # Apply only to this child. Do not fill a disk or change the host's limits.
    signal.signal(signal.SIGXFSZ, signal.SIG_IGN)
    resource.setrlimit(resource.RLIMIT_FSIZE, (0, 0))


with tempfile.TemporaryDirectory() as tmp:
    env = dict(os.environ, XDG_STATE_HOME=tmp)
    root = Path(tmp)/"blackbox"
    root.mkdir(mode=0o700)
    raw = root/"current.jsonl"
    hist = root/"history.sqlite"
    once = ("--record", "--interval", 100, "--count", 1)
    consent = root/"process-monitor"
    source = Path(tmp)/"untouched"
    source.write_text("on")
    for make in (lambda: consent.symlink_to(source), lambda: os.link(source, consent),
                 lambda: os.mkfifo(consent)):
        make()
        assert run("--process-monitor").stdout.strip() == b"off"
        consent.unlink()
    (root/"alerts.json").write_text('{"desktop":true,"hold":1,"cooldown":30}'+" "*5000)
    assert not json.loads(run("--alerts").stdout)["desktop"]
    root.chmod(0o755)
    run(*once, code=1)
    assert not raw.exists()
    root.chmod(0o700)
    run(*once)
    for suffix in ("-wal", "-shm", "-journal"):
        companion = Path(str(hist)+suffix)
        companion.symlink_to(source)
        run("--timeline", 60, code=1)
        companion.unlink()
    backup = root/"healthy"
    hist.rename(backup)
    for make in (lambda: hist.symlink_to(source), lambda: os.link(source, hist)):
        make()
        assert b"archive unavailable" in run(*once).stderr
        hist.unlink()
    assert source.read_text() == "on"
    hist.write_bytes(b"invalid archive"*100)
    original = hist.read_bytes()
    assert b"archive unavailable" in run(*once).stderr
    assert hist.read_bytes() == original
    run("--timeline", 60, code=1)
    hist.rename(root/"quarantined")
    backup.rename(hist)
    run(*once)
    assert json.loads(run("--timeline", 60).stdout)
    before = raw.read_bytes()
    run(*once, code=1, preexec_fn=limit_writes)
    assert raw.read_bytes() == before
    # Keep SQLite companion files open so the limit reaches the export write.
    with sqlite3.connect(hist) as db:
        db.execute("SELECT count(*) FROM peaks").fetchone()
        p = run("--export", "csv", 60, "--save", code=1, preexec_fn=limit_writes)
        assert b"Cannot create private" in p.stderr, p.stderr[:200]
    db.close()
    assert not list((root/"exports").iterdir())
    run(*once)
    for i in range(5):
        size = raw.stat().st_size
        writer = subprocess.Popen(["./blackbox", "--record", "--interval", "100"], env=env)
        try:
            deadline = time.monotonic()+4
            while raw.stat().st_size == size:
                assert time.monotonic() < deadline and writer.poll() is None
                time.sleep(.01)
            run(*once, code=3)
        finally:
            writer.kill()
            writer.wait()
        with raw.open("ab") as f:
            f.write(b'{"time":"unfinished')
        run(*once)
        assert all(json.loads(line)["time"].endswith("Z") for line in raw.read_bytes().splitlines())
    with sqlite3.connect(hist) as db:
        assert db.execute("PRAGMA integrity_check").fetchone() == ("ok",)
    print("Private files, archive fallback/restore, file limits and 5 forced restarts passed")
