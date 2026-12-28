#!/usr/bin/env bash
# Run from a checkout with a freshly built release executable.
set -euo pipefail
cd "$(dirname "$0")/.."
id=sthuizen.blackbox
target="${XDG_CONFIG_HOME:-$HOME/.config}"
plugin="$target/omarchy/plugins/$id"
omarchy plugin validate "plugin/$id"
tools/install-linux.sh
for file in manifest.json BarWidget.qml Explorer.qml Crashes.qml Hardware.qml Activity.qml Boot.qml Anomalies.qml Replay.qml Export.qml Captures.qml Viewer.qml i18n/en.json; do
    install -Dm644 "plugin/$id/$file" "$plugin/$file"
done
omarchy-shell shell rescanPlugins
omarchy plugin enable "$id" --section tray
echo 'Installed Blackbox. The recorder service state is unchanged.'
