#!/usr/bin/env bash
# Run from a checkout with a freshly built release executable.
set -euo pipefail
cd "$(dirname "$0")/.."
id=sthuizen.blackbox
target="${XDG_CONFIG_HOME:-$HOME/.config}"
plugin="$target/omarchy/plugins/$id"
omarchy plugin validate "plugin/$id"
test -x blackbox || { echo 'Run blood build --release -o blackbox first' >&2; exit 1; }
install -Dm755 blackbox "$HOME/.local/bin/blackbox.next"
mv -f "$HOME/.local/bin/blackbox.next" "$HOME/.local/bin/blackbox"
install -Dm644 systemd/blackbox.service "$target/systemd/user/blackbox.service"
install -Dm755 tools/blackbox-stability "$HOME/.local/bin/blackbox-stability"
install -m644 systemd/blackbox-stability.{service,timer} "$target/systemd/user/"
systemctl --user daemon-reload
for file in manifest.json BarWidget.qml Explorer.qml Viewer.qml i18n/en.json; do
    install -Dm644 "plugin/$id/$file" "$plugin/$file"
done
omarchy-shell shell rescanPlugins
omarchy plugin enable "$id" --section tray
echo 'Installed Blackbox. The recorder service state is unchanged.'
