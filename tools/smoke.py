"""Check the compiled CLI against a running Linux kernel."""
import datetime
import json
import subprocess

def run(*args, code=0):
    p = subprocess.run(["./blackbox", *args], capture_output=True,
                       text=True, timeout=5)
    assert p.returncode == code, (p.returncode, p.stderr)
    return p.stdout

assert "Usage: blackbox" in run("--help")
assert not run("--dashboard", code=2)
assert not run("--count", "0", code=2)
assert not run("--interval", "bad", code=2)
text = run("--interval", "100")
assert all(label in text for label in ("CPU ", "RAM ", "NET RX ", "DISK R "))
assert "$" not in text
rows = run("--interval", "100", "--count", "3", "--json").splitlines()
assert len(rows) == 3
for row in rows:
    r = json.loads(row)
    assert datetime.datetime.fromisoformat(r["time"].replace("Z", "+00:00")).tzinfo
    assert r["elapsed_ms"] >= 90
    assert r["cpu_pct"] is None or 0 <= r["cpu_pct"] <= 100
    assert 0 <= r["ram_used_kib"] <= r["ram_total_kib"] > 0
    for name in ("rx_bps", "tx_bps", "read_bps", "write_bps"):
        assert r[name] is None or r[name] >= 0
print("CLI smoke checks passed")
