# Use Blackbox on Linux without building it

**1.0.0-rc.2 is for testing.** Stable v1.0 requires a passing 30-day stability test. The published archive contains the executable, user service files and optional Omarchy plugin. No compiler, Blood installation, Git checkout, package build or root access is needed.

## 1. Check your system

Run these in a terminal.

```sh
uname -m
getconf GNU_LIBC_VERSION
```

Look for `x86_64` and `glibc 2.38` or newer. The published binary uses the standard loader at `/lib64/ld-linux-x86-64.so.2` and Linux counters in `/proc` and `/sys`. These checks matter more than your distro name. The release was built and tested in Ubuntu 24.04 CI and checked on Arch with Omarchy. On Fedora, Debian, Mint, openSUSE and other distributions, check the local version first. Compatibility on every release has not been tested.

If getconf is unavailable, check `ldd --version` for GNU libc. There is no native RC2 download for ARM, 32-bit Linux, musl-only systems such as stock Alpine, or older glibc. Avoid replacing your system libc to try this candidate.

| What you want | Requirements |
| --- | --- |
| Live terminal dashboard, recorder, reports, exports | Compatible Linux host and a terminal |
| Start automatically at user login | systemd user manager or your own session supervisor |
| Journal-based crash history | journalctl and permission to read relevant events |
| Desktop notifications | notify-send and a desktop notification service |
| Optional stability observer | Python 3.11+ and systemd user services |
| Graphical tray and settings | Omarchy shell. Other desktops use the terminal dashboard. |

## 2. Download and verify

Open a Bash terminal in an empty directory. Use curl, sha256sum, tar and gzip. The commands stop before unpacking if verification fails.

```sh
base=https://github.com/sthuizen/blackbox/releases/download/v1.0.0-rc.2
file=blackbox-1.0.0-rc.2-linux-x86_64.tar.gz
curl -fL "$base/$file" -o "$file" &&
  curl -fL "$base/SHA256SUMS" -o SHA256SUMS &&
  grep -F "  $file" SHA256SUMS | sha256sum -c - &&
  tar -xzf "$file" &&
  cd blackbox-1.0.0-rc.2-linux-x86_64 &&
  ./blackbox --help
```

Expect `OK` and `Blackbox 1.0.0-rc.2`. The shell is now in the extracted directory. The checksum detects download errors and is unsigned.

**Browser download** — save the [prebuilt Linux archive](https://github.com/sthuizen/blackbox/releases/download/v1.0.0-rc.2/blackbox-1.0.0-rc.2-linux-x86_64.tar.gz). Skip GitHub’s source archives and PKGBUILD. In the download directory, run the same block with both curl lines omitted after also downloading SHA256SUMS. You can also compare `sha256sum blackbox-1.0.0-rc.2-linux-x86_64.tar.gz` to the archive line in [SHA256SUMS](https://github.com/sthuizen/blackbox/releases/download/v1.0.0-rc.2/SHA256SUMS).

## 3. Try it without installing

```sh
./blackbox --interval 250 --count 4 --json
./blackbox --dashboard
```

Expect four readings, then a live terminal display. Press Space to pause, use the arrow keys to inspect readings and press q to quit. This does not start a background recorder. For a portable setup, keep this directory and use `./blackbox` in place of `blackbox` below.

## 4. Optional per-user install

Run the following from the extracted directory. Check for an existing program named blackbox first. The installer replaces `~/.local/bin/blackbox` if present.

```sh
tools/install-linux.sh
export PATH="$HOME/.local/bin:$PATH"
blackbox --help
```

On Omarchy, substitute `tools/install-omarchy.sh` for the first command to add the tray. Neither installer enables recording on a fresh install. Add the export line to your shell profile if needed for future terminals. You can always use `"$HOME/.local/bin/blackbox"` directly.

## 5. Choose one recorder

**With a systemd user session**, start now and at future logins. This does not guarantee recording before login or after logout.

```sh
systemctl --user enable --now blackbox.service
systemctl --user is-active blackbox.service
```

Expect `active`. For this session only, use `systemctl --user start blackbox.service` instead. Stop and disable login recording with `systemctl --user disable --now blackbox.service`.

**Without systemd**, run the recorder in one terminal and inspect it from another. Ctrl+C stops recording. For persistence, configure your desktop’s startup applications or user supervisor to run the absolute path to `~/.local/bin/blackbox` with argument `--record`. Expand the home directory in the command field. Do not start a second recorder.

```sh
blackbox --record
```

**For a short trial** with no other recorder running, use `blackbox --record --count 10`. It stops after ten samples.

## 6. Inspect what happened

Wait a few seconds for the first sample. In a second terminal try these commands one at a time.

```sh
blackbox --recorded
blackbox --recorded --dashboard
blackbox --report 5
blackbox --timeline 60
blackbox --export json 60 --preview
```

The saved dashboard follows the recorder. Press q to return to the shell. The report summarizes flagged minutes in the last five minutes. Zero flagged minutes is normal. The timeline shows the last hour of recorded minute peaks. Data begins when recording starts. Preview an export before sharing it.

The default interval is one second and minute history lasts seven days. Two rotating raw files use up to 16 MiB in total. SQLite archives and saved exports use additional space. History stays under `$XDG_STATE_HOME/blackbox` or `~/.local/state/blackbox`. Process history is optional and can reveal app names. See the [full feature guide](../README.md) for settings, alerts, hardware, replay and retention.

## Troubleshooting

- **File exists but fails to launch** — check architecture, glibc and the loader in step 1. A `GLIBC_2.38` error means this download cannot run with the installed libc.
- **Permission denied** — use a directory that permits executables. Extract with tar to preserve permissions.
- **Command missing or wrong application opens** — run `./blackbox --help` in the extracted folder or use the full installed path. Check `command -v blackbox`.
- **Cannot connect to the user bus** — run from your own desktop session or choose foreground recording. Do not use sudo.
- **No history** — check `systemctl --user status blackbox.service` and `journalctl --user -u blackbox.service -n 30` on systemd. Otherwise check the recording terminal. Use the same user and state directory for both commands. Exit 3 means another recorder holds the lock.
- **Missing GPU, temperature or battery readings** — relevant sensors may be absent or inaccessible. Other metrics can still work.

## Stop or uninstall

For a portable trial, stop the recorder, remove any startup entry you created and discard the extracted folder. For an installed copy, stop the recorder as above. If you enabled optional timers or workers, list them with `systemctl --user list-unit-files 'blackbox*'` and disable each active service or timer with `systemctl --user disable --now UNIT`, replacing UNIT with its full name. On Omarchy disable the tray plugin first. Close any dashboards.

Remove only the Blackbox files you installed under `~/.local/bin` (blackbox and optionally blackbox-stability), the matching Blackbox units under `${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user` and, if installed, the `omarchy/plugins/sthuizen.blackbox` folder under that config root. Run `systemctl --user daemon-reload` if using systemd. Uninstalling leaves private history intact. Back it up before deciding whether to delete the Blackbox state directory.

## Upgrade or roll back from 0.16.0

Keep the previous executable and its matching installer. For a consistent backup, close the viewer, note active units, stop the Blackbox timers and writers, and copy the full private state directory including SQLite companion files. Its default location is `~/.local/state/blackbox` or `$XDG_STATE_HOME/blackbox`. Stopping services creates a measurable gap.

Run the matching installer from the new distribution. This preserves user settings, history and service enablement. Long-running processes keep their existing code until the next launch. To switch active workers immediately, accept a brief interruption and run the following.

```sh
systemctl --user try-restart blackbox.service blackbox-io.service blackbox-capture.service
~/.local/bin/blackbox --help
~/.local/bin/blackbox --timeline 60
```

Resume any previously active units you stopped for backup. To roll back, repeat with the retained 0.16.0 build and installer. No schema migration is required for this candidate. Restore a backup only with all writers stopped and keep any newer history separately. See the [README](../README.md) for optional timers, service removal and data retention.
