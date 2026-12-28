"""Controlled loopback and disk load. Never report real process names or endpoints."""
import json
import os
from pathlib import Path
import resource
import shutil
import socket
import sqlite3
import statistics
import subprocess
import sys
import tempfile
import threading
import time


def run(*args, code=0, path=None):
    e = env if path is None else dict(env, PATH=path)
    result = subprocess.run(["./blackbox", *map(str,args)], env=e, capture_output=True,
                            text=True, timeout=15)
    assert result.returncode == code, (args, result.returncode, result.stderr)
    assert "127.0.0.1" not in result.stdout and "private-fixture" not in result.stdout
    if result.stdout:
        return json.loads(result.stdout)


def load():
    chunk = b"x" * 65536
    with (root / "private-fixture").open("wb", buffering=0) as f:
        while not done.is_set():
            sender.sendall(chunk)
            assert len(receiver.recv(len(chunk), socket.MSG_WAITALL)) == len(chunk)
            f.write(chunk)
            os.fsync(f.fileno())
            if f.tell() >= 4194304:
                f.seek(0)
            done.wait(.025)


def cpu():
    u = resource.getrusage(resource.RUSAGE_CHILDREN)
    return u.ru_utime + u.ru_stime


with tempfile.TemporaryDirectory(dir=".") as tmp:
    root = Path(tmp).resolve()
    env = dict(os.environ, XDG_STATE_HOME=str(root))
    folder = root / "blackbox"
    for args in [("--io",0), ("--io",1000,2), ("--io-record",10), ("--io-record",250,0),
                 ("--io-history",0), ("--io-history",10080,1), ("--io-history",1,"bad")]:
        run(*args,code=2)
    assert run("--io") == {"enabled":False,"disk":None,"tcp":None}
    assert not folder.exists()
    run("--io-record",250,1)
    assert not (folder/"io.sqlite").exists()
    (folder/"process-monitor").write_text("on")
    assert run("--io",250,path=tmp)["tcp"] is None
    with socket.socket() as listener, socket.socket() as sender:
        listener.bind(("127.0.0.1",0))
        listener.listen()
        sender.connect(listener.getsockname())
        receiver, _ = listener.accept()
        done = threading.Event()
        initial = Path("/proc/self/io").read_text()
        worker = threading.Thread(target=load,daemon=True)
        worker.start()
        try:
            live = run("--io",750)
            assert live["disk"]["observed"] > 0
            if shutil.which("ss"):
                matches = [r for r in live["tcp"]["rows"] if r["pid"] == os.getpid()]
                assert matches and min(matches[0]["input_bps"], matches[0]["output_bps"]) > 0
            def writes(s):
                return int(s.split("\nwrite_bytes: ")[1].splitlines()[0])
            if writes(Path("/proc/self/io").read_text()) > writes(initial):
                assert any(r["pid"]==os.getpid() and r["output_bps"]>0 for r in live["disk"]["rows"])
            run("--io-record",500,2)
        finally:
            done.set()
            worker.join(timeout=2)
            receiver.close()
    view = run("--io-history",2)
    assert view["disk"]["total_bps"] > 0 or writes(initial)==writes(Path("/proc/self/io").read_text())
    if shutil.which("ss"):
        assert view["tcp"]["total_bps"] > 0
    for f in [view["disk"],view["tcp"]]:
        if f:
            assert len(f["rows"]) <= 5
            for r in f["rows"]:
                assert set(r)=={"name","pid","input_bps","output_bps"} and "/" not in r["name"]
    assert run("--io-history",1,10)["disk"] is None
    archive = folder/"io.sqlite"
    assert b"127.0.0.1" not in archive.read_bytes()
    with sqlite3.connect(archive) as db:
        db.execute("INSERT INTO leaders VALUES(0,0,0,'{}')")
        db.commit()
        (folder/"process-monitor").write_text("off")
        run("--io-record",250,1)
        assert db.execute("SELECT count(*) FROM leaders WHERE slot=0").fetchone()==(0,)
        assert db.execute("PRAGMA integrity_check").fetchone()==("ok",)
    print("I/O privacy, disk write, network fallback, retention and archive passed")
    if shutil.which("ss"):
        print("Bidirectional TCP loopback attribution passed")
    if "--measure" in sys.argv:
        (folder/"process-monitor").write_text("on")
        for args,n in [(("--io",1000),5),(("--io-history",60),10),(("--io-record",10000,3),1)]:
            wall,cost=[],[]
            for i in range(n):
                t,c=time.perf_counter(),cpu()
                run(*args) if args[0]!="--io-record" else subprocess.run(
                    ["./blackbox",*map(str,args)],env=env,timeout=50,check=True)
                wall.append((time.perf_counter()-t)*1000)
                cost.append((cpu()-c)*1000)
            print(args[0],round(statistics.median(wall),2),round(statistics.median(cost),2),flush=True)
