#!/usr/bin/env bash
# Exercise the real Qt controls without touching the user's service or data.
set -euo pipefail
cd "$(dirname "$0")/.."
plugin="$PWD/plugin/sthuizen.blackbox"
omarchy plugin validate "$plugin"
tmp=$(mktemp -d)
trap 'rm -r -- "$tmp"' EXIT
mkdir "$tmp/shell"
for item in "${OMARCHY_PATH:-/usr/share/omarchy}"/shell/*; do
    [[ $(basename "$item") == shell.qml ]] || ln -s "$item" "$tmp/shell/"
done
export XDG_STATE_HOME="$tmp/state" BB_ROOT="$PWD" BB_TEMP="$tmp"
./blackbox --process-monitor on >/dev/null
./blackbox --record --count 1 --interval 100
./blackbox --hardware-sample
./blackbox --io-record 250 1
python3 - <<'SEED'
import os, sqlite3, time
minute = int(time.time() // 60)
with sqlite3.connect(os.environ["XDG_STATE_HOME"] + "/blackbox/history.sqlite") as db:
    db.executemany("INSERT OR REPLACE INTO peaks VALUES(?,?,?,?,?,?,?,?,?,?)",
        ((minute-i, 95 if i==10 else 8, 45, 0, 0, 0, 0, -1, 55, -1) for i in range(1,181) if i!=11))
    db.execute("INSERT INTO incidents VALUES(?,?)", ((minute-10)*60000+123, "CPU 95%"))
with sqlite3.connect(os.environ["XDG_STATE_HOME"] + "/blackbox/captures.sqlite") as db:
    db.execute("CREATE TABLE marks(stamp INTEGER PRIMARY KEY,manual INTEGER)")
    db.execute("CREATE TABLE samples(second INTEGER PRIMARY KEY,cpu,ram,rx,tx,rd,wr,gpu,temp,power)")
    focus=(minute-10)*60
    db.execute("INSERT INTO marks VALUES(?,0)", (focus,))
    db.executemany("INSERT INTO samples VALUES(?,?,?,?,?,?,?,?,?,?)",
        ((focus+i, 95 if i==0 else 8, 45, 0, 0, 0, 0, -1, 55, -1) for i in range(-60,61) if i!=-1))
SEED
cat > "$tmp/systemctl" <<'SH'
#!/usr/bin/env bash
set -eu
cd "$BB_TEMP"
case "$2" in
    start) touch running ;;
    stop) rm running ;;
    enable) touch enabled ;;
    disable) rm enabled ;;
    show)
        if [[ $3 == -p ]]; then
            echo "SystemState=running"
            echo "UserspaceTimestampMonotonic=1500000"
            echo "FinishTimestampMonotonic=3500000"
            exit
        elif [[ $3 == --all ]]; then
            printf 'Id=demo.service\nActiveState=active\nInactiveExitTimestampMonotonic=1700000\nActiveEnterTimestampMonotonic=2100000\nNRestarts=1\n'
            printf '\nId=skip.service\nActiveState=inactive\nResult=exec-condition\nNRestarts=0\n'
            exit
        fi
        if test -f running; then echo ActiveState=active; else echo ActiveState=inactive; fi
        if test -f enabled; then echo UnitFileState=enabled; else echo UnitFileState=disabled; fi ;;
    *) exit 2 ;;
esac
SH
cat > "$tmp/journalctl" <<'SH'
#!/usr/bin/env bash
case "$*" in
    *KERNEL_USEC*) echo '{"MESSAGE_ID":"b07a249cd024414a82dd00cd181378ff","_PID":"1","KERNEL_USEC":"1000000","USERSPACE_USEC":"2000000","__REALTIME_TIMESTAMP":"1700000000000000"}' ;;
    *--boot=-1*) exit 1 ;;
    *--priority=warning*) echo '{"PRIORITY":"4"}' ;;
    *) printf '{"MESSAGE_ID":"fc2e22bc6ee647b6b90729ab34a250b1","_UID":"%s","COREDUMP_PID":"420","COREDUMP_SIGNAL":"11","COREDUMP_EXE":"/private/demo-app","__REALTIME_TIMESTAMP":"%s000000"}\n' "$UID" "$(( $(date +%s)+60 ))" ;;
esac
SH
cat > "$tmp/mock-agent" <<'SH'
#!/usr/bin/env bash
[[ "$#" == 3 && $1 == --pick && $2 == --prompt ]] || exit 2
printf '%s' "$3" > "$BB_TEMP/sent"
SH
chmod +x "$tmp/systemctl" "$tmp/journalctl" "$tmp/mock-agent"
export PATH="$tmp:$PATH"
./blackbox --integration omarchy >/dev/null
cp tools/test-plugin.qml "$tmp/shell/shell.qml"
export QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software QT_QPA_PLATFORMTHEME= QT_STYLE_OVERRIDE=
timeout 20 qs -p "$tmp/shell" --no-color >"$tmp/log" 2>&1 || { cat "$tmp/log"; exit 1; }
if grep -Eq 'TypeError|ReferenceError|TEST FAILED|Binding loop|Cannot assign' "$tmp/log" || ! grep -q 'TEST PASSED' "$tmp/log"; then
    cat "$tmp/log"
    exit 1
fi
./blackbox --settings | grep -q '"interval":1500'
./blackbox --alerts | grep -q '"hold":17'
grep -q "omarchy-diagnose-crash" "$tmp/sent"
grep -q "PID 420" "$tmp/sent"
if grep -Eq "/private|demo-app" "$tmp/sent"; then exit 1; fi
grep -q '"utc":' "$XDG_STATE_HOME/blackbox/exports/blackbox-1.json"
grep -q '"read_bps":' "$XDG_STATE_HOME/blackbox/exports/blackbox-1.json"
grep -q "Relative time" "$XDG_STATE_HOME/blackbox/exports/blackbox-1.html"
echo "Omarchy viewer controls passed"
