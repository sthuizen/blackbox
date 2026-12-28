"""Verify field redaction and equivalent rows in three formats using temporary data."""
import csv
from html.parser import HTMLParser
import io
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


class Table(HTMLParser):
    def __init__(self):
        super().__init__()
        self.rows = []
        self.cell = False

    def handle_starttag(self, tag, attrs):
        assert tag not in ("script", "img", "iframe", "link", "object", "form")
        if tag == "tr":
            self.rows.append([])
        if tag in ("th", "td"):
            self.cell = True
            self.rows[-1].append("")

    def handle_endtag(self, tag):
        if tag in ("th", "td"):
            self.cell = False

    def handle_data(self, data):
        if self.cell:
            self.rows[-1][-1] += data


def run(*args, code=0):
    p = subprocess.run(["./blackbox", "--export", *map(str, args)], env=env,
                       capture_output=True, timeout=20)
    assert p.returncode == code, (args, p.returncode, p.stderr)
    assert not code or not p.stdout
    return p.stdout.decode()


def cpu():
    r = resource.getrusage(resource.RUSAGE_CHILDREN)
    return r.ru_utime + r.ru_stime


with tempfile.TemporaryDirectory() as tmp:
    env = dict(os.environ, XDG_STATE_HOME=tmp)
    root = Path(tmp) / "blackbox"
    end = int(time.time()//60)-2
    for args in [("xml", 60), ("csv", 0), ("json", 43201), ("json", 1, "--until"),
                 ("html", 60, "--save", "--preview"), ("html", 60, "--unknown"),
                 ("csv", 1441, "--apps"), ("json", 1, -1), ("json", 61, 43200)]:
        run(*args, code=2)
    run("csv", 10, "--save", code=1)
    assert not root.exists()
    root.mkdir(mode=0o700)
    with sqlite3.connect(root/"history.sqlite") as db:
        db.execute("CREATE TABLE peaks(minute INTEGER PRIMARY KEY,cpu,ram,rx,tx,rd,wr,gpu,temp,power)")
        db.execute("CREATE TABLE incidents(stamp INTEGER PRIMARY KEY,message TEXT)")
        db.execute("INSERT INTO incidents VALUES(?,?)", (end*60000, "<script>private</script>"))
        db.executemany("INSERT INTO peaks VALUES(?,?,?,?,?,?,?,?,?,?)",
                       ((end-i, i % 100, 40, 987654, 123456, 432109, 321098, -1, 67, 56789)
                        for i in range(43200) if i != 2))
    with sqlite3.connect(root/"processes.sqlite") as db:
        db.execute("CREATE TABLE leaders(slot INTEGER PRIMARY KEY,score,stamp,data)")
        for i, name in enumerate(["-demo", "sample-app", "=formula", "<script>", "/private/path", "a,b"]):
            record = dict(name=name, pid=3987123, cpu_bp=512, rss_kib=300)
            db.execute("INSERT INTO leaders VALUES(?,?,?,?)",
                       (end*2+1-i, 55, end*60000, json.dumps([record])))
    base = [6, "--until", end]
    flags = ["--disk", "--network", "--sensors", "--utc", "--apps"]
    for options in [[], *[[flag] for flag in flags], flags]:
        output = [run(fmt, *base, *options) for fmt in ("html", "csv", "json")]
        for text in output:
            for word in ("private", "3987123", "<script>", "formula", "a,b"):
                assert word not in text
            for flag, value in zip(flags, ["432109", "987654", "56789", "T", "sample-app"]):
                if flag != "--utc":
                    assert (value in text) == (flag in options)
        table = Table()
        table.feed(output[0])
        rows = list(csv.reader(io.StringIO(output[1])))
        assert table.rows == rows and len(rows) == 6
        assert all(not v.startswith(("=", "+", "-", "@")) for row in rows for v in row)
        parsed = json.loads(output[2])["rows"]
        assert list(parsed[0]) == rows[0]
        assert ("utc" in parsed[0]) == ("--utc" in options)
        assert [r["minute_offset"] for r in parsed] == [0, 1, 2, 4, 5]
        assert parsed[-1]["cpu_pct"] == 0 and parsed[-1]["gpu_pct"] is None
        assert parsed[-1]["incidents"] == 1 and parsed[0]["incidents"] == 0
        for r, row in zip(parsed, rows[1:]):
            assert ["" if v is None else str(v) for v in r.values()] == row
        preview = json.loads(run("html", *base, *options, "--preview"))
        assert preview["columns"] == rows[0] and preview["sample"] == rows[1]
    folder = root/"exports"
    assert not folder.exists()
    elsewhere = Path(tmp)/"elsewhere"
    elsewhere.mkdir(mode=0o700)
    folder.symlink_to(elsewhere)
    run("csv", *base, "--save", code=1)
    assert not list(elsewhere.iterdir())
    folder.unlink()
    for fmt in ("csv", "json", "html"):
        path = Path(run(fmt, *base, "--save").strip())
        assert path.parent == folder and path.suffix == "."+fmt
        assert path.stat().st_mode & 0o777 == 0o600 and folder.stat().st_mode & 0o777 == 0o700
        assert path.read_bytes() == run(fmt, *base).encode()
        assert path != Path(run(fmt, *base, "--save").strip())
    assert json.loads(run("html", 43200, "--until", end, "--preview"))["rows"] == 1440
    large = json.loads(run("json", 43200))["rows"]
    assert len(large) == 1440 and large[0]["bucket_minutes"] == 30
    assert large[-1]["incidents"] == 1
    print("HTML, CSV, JSON parity, redaction, preview, permissions and bounds passed")
    if "--measure" in sys.argv:
        for fmt in ("json", "csv", "html"):
            for span in (60, 43200):
                wall, cost = [], []
                for _ in range(10):
                    t, c = time.perf_counter(), cpu()
                    data = run(fmt, span)
                    wall.append((time.perf_counter()-t)*1000)
                    cost.append((cpu()-c)*1000)
                print(fmt, span, len(data.encode()), "bytes", round(statistics.median(wall), 2),
                      "ms wall", round(statistics.median(cost), 2), "ms CPU")
