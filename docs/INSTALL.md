# Trying Blackbox 1.0.0-rc.1

Use Linux x86-64 with glibc, procfs and sysfs. GitHub builds the binary on Ubuntu 24.04. Older glibc versions may require a source build. The CLI works without systemd. Optional features use systemd user units, Python 3.11+ for the stability observer, notify-send for alerts and the Omarchy shell for the tray.

## Verify and try without installing

Use a new directory outside the source tree. Download the three assets from the [GitHub prerelease](https://github.com/sthuizen/blackbox/releases/tag/v1.0.0-rc.1) or use GitHub CLI.

```sh
gh release download v1.0.0-rc.1 -R sthuizen/blackbox -p '*.tar.gz' -p SHA256SUMS -p PKGBUILD
sha256sum -c SHA256SUMS
tar -xzf blackbox-1.0.0-rc.1-linux-x86_64.tar.gz
cd blackbox-1.0.0-rc.1-linux-x86_64
./blackbox --help
./blackbox --interval 250 --count 4 --json
```

Stop if either checksum fails. The manifest is distributed alongside the assets and provides no independent signature.

## Install for one account

From the extracted folder run `tools/install-linux.sh` as your normal user. On Omarchy use `tools/install-omarchy.sh` instead to install the tray as well. Add `~/.local/bin` to PATH. For optional continuous recording on a systemd desktop, run the following after installation.

```sh
systemctl --user enable --now blackbox.service
systemctl --user status blackbox.service
~/.local/bin/blackbox --timeline 60
```

## Arch package

From the verified download directory containing PKGBUILD, inspect it and build as your normal user with base-devel installed. Keep makepkg working files outside the Blood checkout. This recipe is staged for AUR review.

```sh
less PKGBUILD
makepkg -si
blackbox-monitor --help
```

The package installs the CLI as `/usr/bin/blackbox-monitor` to avoid a name conflict. It places the full distribution in `/usr/lib/blackbox-monitor`. For the tray or user services, run the desired installer from that directory. This copies files into your account. Repeat the same installer after a package update. Removing `blackbox-monitor-bin` with pacman leaves these copies and your history in place.

## Upgrade or roll back from 0.16.0

Keep the previous build and its matching installer. For a consistent backup, close the viewer, note active units, stop the Blackbox timers and writers, and copy the full private state directory including SQLite companion files. Its default location is `~/.local/state/blackbox` or `$XDG_STATE_HOME/blackbox`. Stopping services creates a measurable gap.

Run the matching installer from the new distribution. This preserves user settings, history and service enablement. Long-running processes keep their existing code until the next launch. To switch active workers immediately, accept a brief interruption and run the following.

```sh
systemctl --user try-restart blackbox.service blackbox-io.service blackbox-capture.service
~/.local/bin/blackbox --help
~/.local/bin/blackbox --timeline 60
```

Resume any previously active units you stopped for backup. To roll back, repeat with the retained 0.16.0 build and installer. No schema migration is required for this candidate. Restore a backup only with all writers stopped and keep any newer history separately. See the [README](../README.md) for optional timers, service removal and data retention.
