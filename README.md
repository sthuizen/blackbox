# Blackbox

[![Linux checks](https://github.com/sthuizen/blackbox/actions/workflows/test.yml/badge.svg)](https://github.com/sthuizen/blackbox/actions/workflows/test.yml) [![MIT license](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

A small Linux system monitor built for Omarchy in [Blood](https://github.com/anomalyco/blood). The longer-term goal is a desktop flight recorder that can answer “what happened just before my laptop slowed down?”

**Phase 3 adds an opt-in background recorder.** Look back at activity before you opened the dashboard. Live commands remain memory-only. Recording needs no root privileges and makes no network requests. No desktop session or Hyprland dependency is required.

```text
2026-01-01T12:00:00Z  CPU 8%  RAM 4200/15872 MiB  NET RX 31 KiB/s  TX 2 KiB/s  DISK R 0 B/s  W 6 MiB/s
```

This is also a public experiment in AI-assisted development. The [experiment log](EXPERIMENT.md) tracks build times, resource use, compiler feedback and mistakes as the project grows.

## Build and run

Use Linux with procfs and sysfs mounted, Clang 16+ and [Blood 0.0.25](https://github.com/anomalyco/blood/releases/tag/v0.0.25). Blood is pre-alpha. Later toolchains may introduce breaking changes. CI checks Linux x86-64.

```sh
git clone https://github.com/sthuizen/blackbox.git
cd blackbox
blood pkg fetch
blood build --release -o blackbox
./blackbox --dashboard
./blackbox
./blackbox --watch
./blackbox --interval 250 --count 8 --json
```

To install for your account, run `install -Dm755 blackbox ~/.local/bin/blackbox` with `~/.local/bin` on PATH. Remove that file to uninstall. No service is enabled.

| Option | Behavior |
| --- | --- |
| `--interval MS` | Wait 100–60000 ms between samples. Default 1000. |
| `--count N` | Print N readings, then exit. Default 1. |
| `--dashboard` | Interactive graphs from live counters or saved readings. |
| `--record` | Append readings until stopped, or stop after `--count N`. |
| `--recorded` | Read up to 240 recent readings or follow them in the dashboard. |
| `--watch` | Stream until Ctrl+C. Mutually exclusive with count. |
| `--json` | Print one JSON object per reading. |
| `-h`, `--help` | Show usage. |

The first live reading takes one interval because rates require two samples. Add the time spent collecting and printing to estimate the actual period. Invalid arguments exit with 2. Missing required CPU or memory data exits with 1.

## Background recorder

Try a short capture without installing a service. This writes to the same local history used by the service. Only one writer is allowed per state directory.

```sh
blackbox --record --count 10
blackbox --recorded
blackbox --recorded --count 10 --json
blackbox --recorded --dashboard
```

### Run at login with systemd

Install the binary as described above, then run these commands from the checkout. Omit `enable --now` if you only want to install the unit. For a one-off session use `systemctl --user start blackbox.service`.

```sh
install -Dm644 systemd/blackbox.service ~/.config/systemd/user/blackbox.service
systemctl --user daemon-reload
systemctl --user enable --now blackbox.service
systemctl --user status blackbox.service
```

The recorder samples once per second by default. It runs under your user manager, independently of the terminal. It restarts five seconds after a failure, subject to systemd start limits. Exit 3 indicates another writer and suppresses restart. Inspect errors with `journalctl --user -u blackbox.service -n 30`. Stop recording and disable future starts with `systemctl --user disable --now blackbox.service`. This preserves saved data. To uninstall, remove the unit and executable after stopping, then run `systemctl --user daemon-reload`.

### Reading saved data

`--recorded` shows the last available reading, even if the recorder is stopped. Add `--count 1` through `--count 240` for the most recent N in chronological order. With no readable data the command exits 1. In `--recorded --dashboard`, **SAVED** means the viewer follows the files. Check the UTC date and time to judge freshness. The dashboard waits for data if the recorder has not started. Its interval controls polling only. Gaps between sessions are not filled. Use the regular `--dashboard` for independent live sampling.

### Storage and privacy

Blackbox records UTC timestamps, sample durations and aggregate CPU, RAM, disk and network counters. It collects no process names, window titles, addresses or payloads. Activity patterns may still reveal when you use your computer.

Files live in `$XDG_STATE_HOME/blackbox`, falling back to `~/.local/state/blackbox`. The writer creates a private directory (0700) and files (0600). A kernel lock on `writer.lock` prevents duplicate writers. Leave that file in place while recording. To clear history, stop the recorder and remove `current.jsonl` and `previous.jsonl` from this directory.

Each segment holds up to 8 MiB of newline-delimited JSON. Rotation replaces the previous segment, keeping at most 16 MiB of log data. At one sample per second, the measured average record size suggests roughly 13–26 hours of history after the first rotation. Actual retention depends on record size and cadence. The viewer reads bounded tails and skips malformed rows. For older data, inspect the files directly. Indexed time-range queries are planned for phase 4.

The writer requests a data flush about every 30 seconds, on rotation and on the last sample of a finite run. A crash can lose recent data. The reader ignores incomplete final records, and a restarted writer trims an unfinished suffix. This is a diagnostic log, not a durable audit trail.

## Terminal dashboard

Run `blackbox --dashboard` in a UTF-8 terminal at least 48 columns wide and 12 rows tall. Try `blackbox --dashboard --interval 250` for a faster trace. The dashboard uses the alternate screen and adapts when the window changes size.

```text
 BLACKBOX    LIVE    1000 ms    24/240
 12:00:00 UTC   now   RAM 4200/15872 MiB
› CPU             8%  │▁▁▂▂▁▁▂▅▇█▆▂▂▁▂▁▁▁▂▂▁▂▁▁
  RAM            26%  │▂▂▂▂▂▂▂▂▂▃▃▃▃▃▂▂▂▂▂▂▂▂▂▂
  RX        31 KiB/s  │····▁▂▅▇█▅▂·········▁▂▁▂
  TX         2 KiB/s  │····▁▁▂▂█▁▁···▂▂···▁▃▁▁▁
  READ         0 B/s  │···▂█▅··················
  WRITE      6 MiB/s  │·········▂▇▇█··········▃
 CPU     peak 98%   / 24 samples
 ↑↓ select  ←→ seek  Space pause/live  ?  q quit
```

Each column in this example represents one sample. The right edge is the selected reading. Values at left and the UTC clock follow that reading. CPU and RAM use a fixed 0–100% scale. Each I/O graph scales independently to its visible peak. A dot means zero and × means unavailable.

| Key | Action |
| --- | --- |
| ↑ / ↓ or k / j | Select the metric for the peak summary |
| ← / → or h / l | Step one reading back or forward. Reaching the newest reading resumes live mode. |
| Space | Hold the current view or jump back to live |
| ? | Show or dismiss help |
| q or Ctrl+C | Exit |

Collection continues during pause. The negative number beside the clock counts samples behind live. When the selected sample expires, the cursor follows the oldest retained reading. At the default interval the buffer holds about four minutes. At 250 ms it holds about one minute. Closing the dashboard discards its memory buffer. A separately running recorder continues collecting.

## Reading the numbers

| JSON fields | Meaning |
| --- | --- |
| `time`, `elapsed_ms` | UTC timestamp and measured monotonic interval in whole milliseconds |
| `cpu_pct` | Aggregate busy percentage rounded to an integer. Idle includes I/O wait. Guest time is already in user and nice. |
| `ram_used_kib`, `ram_total_kib` | MemTotal minus MemAvailable, and MemTotal, in KiB |
| `rx_bps`, `tx_bps` | Receive and transmit **bytes per second** across non-loopback interfaces, including virtual ones |
| `read_bps`, `write_bps` | Read and write bytes per second using 512-byte Linux diskstats sectors, limited to devices with a /sys/block/NAME/device entry |

A dash in text or null in JSON means no usable interval. New, removed or reset devices are skipped for that interval. Network bridges, tunnels and virtual interfaces can count traffic more than once. Disk filtering avoids partitions and most stacked devices but can omit virtual storage. Container-visible CPU and memory counters may describe the host.

## Development

```sh
blood test
blood check
blood lint
blood build --release -o blackbox
python3 tools/smoke.py
python3 tools/recorder.py
python3 tools/dashboard.py
```

Python 3.11+ is only used for development checks and measurements. The monitor uses Blood’s standard library and first-party TUI stack. The lockfile pins six packages. Terminal handling uses environment and native-call permissions. See [contributing](CONTRIBUTING.md).

## Roadmap

1. **Live CLI** — complete initial implementation.
2. **Interactive dashboard** — complete with keyboard navigation and scrolling graphs.
3. **Background recorder** — complete with rotation, recovery and a systemd user unit.
4. Local history and timeline queries.
5. Native graphical viewer.
6. Omarchy theme, keybinding and bar integration.
7. Incident summaries backed by recorded evidence.

Independent experiment, unaffiliated with Omarchy or Blood. [MIT licensed](LICENSE).
