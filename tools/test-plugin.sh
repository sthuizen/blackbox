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
        if test -f running; then echo ActiveState=active; else echo ActiveState=inactive; fi
        if test -f enabled; then echo UnitFileState=enabled; else echo UnitFileState=disabled; fi ;;
    *) exit 2 ;;
esac
SH
chmod +x "$tmp/systemctl"
cp tools/test-plugin.qml "$tmp/shell/shell.qml"
export QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software QT_QPA_PLATFORMTHEME= QT_STYLE_OVERRIDE=
timeout 20 qs -p "$tmp/shell" --no-color >"$tmp/log" 2>&1 || { cat "$tmp/log"; exit 1; }
if grep -Eq 'TypeError|ReferenceError|TEST FAILED|Binding loop|Cannot assign' "$tmp/log" || ! grep -q 'TEST PASSED' "$tmp/log"; then
    cat "$tmp/log"
    exit 1
fi
./blackbox --settings | grep -q '"interval":1500'
./blackbox --alerts | grep -q '"hold":17'
echo "Omarchy viewer controls passed"
