"""Isolated systemd fixtures and optional local timing checks. No service changes."""
import json
import os
from pathlib import Path
import resource
import statistics
import subprocess
import sys
import tempfile
import time


def query(*args, env=None):
    raw = subprocess.check_output(["./blackbox", "--boot", *args], env=env, timeout=16)
    return json.loads(raw)


with tempfile.TemporaryDirectory() as root:
    env = dict(os.environ, PATH=root, XDG_STATE_HOME=root)
    missing = query(env=env)
    assert not missing["available"] and not missing["history"] and not missing["manager"]
    assert subprocess.run(["./blackbox", "--boot", "other"], env=env).returncode == 2
    tool = Path(root, "systemctl")
    tool.write_text("""#!/bin/sh
case "$3" in
    -p) printf 'SystemState=degraded\\nUserspaceTimestampMonotonic=1000000\\nFinishTimestampMonotonic=3000000\\n' ;;
    default.target) printf 'Id=demo.target\\nActiveEnterTimestampMonotonic=2500000\\n' ;;
    --all)
        test "$4" = '*.service' || exit 1
        printf 'Id=demo.service\\nActiveState=active\\nInactiveExitTimestampMonotonic=1100000\\nActiveEnterTimestampMonotonic=1600000\\n\\n'
        printf 'Id=broken.service\\nActiveState=failed\\nResult=exit-code\\nNRestarts=3\\nExecStart=private\\n' ;;
    *) exit 1 ;;
esac
""")
    tool.chmod(0o700)
    log = Path(root, "journalctl")
    log.write_text("""#!/bin/sh
echo '{"_PID":"1","MESSAGE_ID":"b07a249cd024414a82dd00cd181378ff","KERNEL_USEC":"800000","USERSPACE_USEC":"2000000","__REALTIME_TIMESTAMP":"1700000000000000","MESSAGE":"private"}'
""")
    log.chmod(0o700)
    system = query(env=env)
    user = query("user", env=env)
    assert user["user"] and not user["history"] and user["kernel_us"] == 0
    assert system["target_us"] == 1500000 and system["history"][0]["at"] == 1700000000
    a, b = system["services"]
    assert a["startup"] and a["activation_us"] == 500000
    assert b["state"] == "failed" and b["result"] == "exit-code" and b["restarts"] == 3
    assert not Path(root, "blackbox").exists() and "private" not in str(system)
print("Boot stages, service attribution, journal history and missing systemd passed")


def cpu():
    r = resource.getrusage(resource.RUSAGE_CHILDREN)
    return r.ru_utime + r.ru_stime


if "--measure" in sys.argv:
    for scope in ("system", "user"):
        wall, cost = [], []
        for _ in range(10):
            t, c = time.perf_counter(), cpu()
            data = query(scope)
            wall.append((time.perf_counter() - t) * 1000)
            cost.append((cpu() - c) * 1000)
        print(scope, len(data["services"]), "units", round(statistics.median(wall), 2),
              "ms wall", round(statistics.median(cost), 2), "ms CPU")
