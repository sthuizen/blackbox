#!/usr/bin/env bash
# Install the local binary and optional user units, leaving enablement to the user.
set -euo pipefail
cd "$(dirname "$0")/.."
target="${XDG_CONFIG_HOME:-$HOME/.config}"
test -x blackbox || { echo 'Run blood build --release -o blackbox first' >&2; exit 1; }
install -Dm755 blackbox "$HOME/.local/bin/blackbox.next"
mv -f "$HOME/.local/bin/blackbox.next" "$HOME/.local/bin/blackbox"
if command -v systemctl >/dev/null; then
    install -Dm644 systemd/blackbox.service "$target/systemd/user/blackbox.service"
    install -m644 systemd/blackbox-io.service "$target/systemd/user/"
    install -m644 systemd/blackbox-capture.service "$target/systemd/user/"
    install -Dm755 tools/blackbox-stability "$HOME/.local/bin/blackbox-stability"
    install -m644 systemd/blackbox-{stability,crashes,hardware}.{service,timer} "$target/systemd/user/"
    systemctl --user daemon-reload || echo 'Reload the systemd user manager when available.' >&2
fi
