"""Isolated structured journal, delayed delivery, coverage and native routing."""
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import sys
import tempfile
import time

with tempfile.TemporaryDirectory() as tmp:
    base = Path(tmp)
    folder = base / "blackbox"
    env = dict(os.environ, XDG_STATE_HOME=tmp, PATH=tmp)
    now = int(time.time())
    at = now - 110
    stamp = at // 60
    core = dict(MESSAGE_ID="fc2e22bc6ee647b6b90729ab34a250b1", _UID=str(os.getuid()),
                COREDUMP_TIMESTAMP=str(at*1000000), COREDUMP_PID="42", COREDUMP_SIGNAL="11",
                COREDUMP_EXE="/secret/demo", COREDUMP_CMDLINE="secret",
                __REALTIME_TIMESTAMP=str((now-1)*1000000))
    (base / "journal").write_text(json.dumps(core)+"\n")
    (base / "boot").write_text(json.dumps(dict(__REALTIME_TIMESTAMP=str((at-1000)*1000000))))

    def helper(name, body):
        p = base / name
        p.write_text('#!/bin/sh\ncd "$XDG_STATE_HOME"\n'+body+'\n')
        p.chmod(0o700)

    helper("journalctl",'''case "$*" in
        *--priority=warning*) echo '{"PRIORITY":"4"}' ;;
        *--boot=-1*MESSAGE_ID=982*) if test -f clean; then echo '{}'; fi ;;
        *--boot=-1*) /bin/cat boot ;;
        *) /bin/cat journal ;;
    esac''')
    helper("systemctl", 'if test -f native; then echo active; else exit 3; fi')
    helper("notify-send", 'echo "$*" >> delivered')

    def run(*args, code=0):
        p = subprocess.run(["./blackbox", *map(str,args)], env=env, text=True,
                           capture_output=True, timeout=10)
        assert p.returncode == code and "secret" not in p.stdout, (args, p.stderr)
        if p.stdout:
            return json.loads(p.stdout)

    for args in [("--crashes",0), ("--evidence",0), ("--evidence",at,61),
                 ("--evidence",at,5,-1), ("--integration","bad")]:
        run(*args,code=2)
    assert run("--crashes")["previous_boot"]["kind"] == "unconfirmed"
    assert run("--crashes")["events"][0]["name"] == ""
    assert run("--evidence",at)["samples"] == []
    (base/"clean").touch()
    assert run("--crashes")["previous_boot"]["kind"] == "shutdown"
    assert run("--integration","standalone")["route"] == "standalone"
    (folder/"process-monitor").write_text("on")
    assert run("--crashes")["events"][0]["name"] == "demo"
    with sqlite3.connect(folder/"history.sqlite") as db:
        db.execute("CREATE TABLE peaks(minute INTEGER PRIMARY KEY,cpu,ram,rx,tx,rd,wr,gpu,temp,power)")
        db.executemany("INSERT INTO peaks VALUES(?,?,30,0,0,0,0,0,51,1)",
                       [(stamp-6,98),(stamp-1,85),(stamp,100)])
    with sqlite3.connect(folder/"processes.sqlite") as db:
        db.execute("CREATE TABLE leaders(slot INTEGER PRIMARY KEY,data TEXT)")
        rows = [dict(pid=42,name="secret",cpu_bp=125,rss_kib=42000)]
        db.execute("INSERT INTO leaders VALUES(?,?)", ((stamp-1)*2,json.dumps(rows)))
    summary = run("--evidence",at,5,42)
    assert summary["warnings"] == 1 and [s["cpu"] for s in summary["samples"]] == [85]
    assert summary["matching"]["seen"] == 1 and summary["matching"]["rss_kib"] == 42000
    marker = folder/"crash-check"
    run("--check-crashes")
    assert not (base/"delivered").exists()
    marker.write_text(str(now-10))
    (base/"native").touch()
    assert run("--integration","auto")["route"] == "omarchy"
    run("--integration","standalone")
    run("--check-crashes")
    assert not (base/"delivered").exists()
    (base/"native").unlink()
    marker.write_text(str(now-10))
    run("--check-crashes")
    run("--check-crashes")
    assert len((base/"delivered").read_text().splitlines()) == 1
    (base/"journalctl").unlink()
    run("--crashes",code=1)
    assert run("--evidence",at)["warnings"] == -1
print("Crash and boot evidence, privacy, pre-event coverage, native suppression and standalone delivery passed")

# Optional live latency measurements. Never print event fields or history.
if "--measure" in sys.argv:
    import statistics
    for args in [("--integration",), ("--crashes","1440"),
                 ("--evidence", str(int(time.time())), "5")]:
        elapsed = []
        for _ in range(10):
            start = time.perf_counter()
            json.loads(subprocess.check_output(["./blackbox", *args], timeout=12))
            elapsed.append((time.perf_counter()-start)*1000)
        print(args[0], "median ms", round(statistics.median(elapsed), 2))
