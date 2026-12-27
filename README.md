# Blackbox

[![Linux checks](https://github.com/sthuizen/blackbox/actions/workflows/test.yml/badge.svg)](https://github.com/sthuizen/blackbox/actions/workflows/test.yml) [![MIT license](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

A small Linux system monitor built for Omarchy in [Blood](https://github.com/anomalyco/blood). The longer-term goal is a desktop flight recorder that can answer “what happened just before my laptop slowed down?”

**Phase 2 adds an interactive dashboard.** Explore the last 240 readings in your terminal or stream JSON to another tool. It needs no root privileges, makes no network requests, and keeps history in memory only. No desktop session or Hyprland dependency is required.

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
| `--dashboard` | Interactive graphs. Combine with `--interval` only. |
| `--watch` | Stream until Ctrl+C. Mutually exclusive with count. |
| `--json` | Print one JSON object per reading. |
| `-h`, `--help` | Show usage. |

The first reading takes one interval because rates require two samples. Add the time spent collecting and printing to estimate the actual period. Invalid arguments exit with 2. Missing required CPU or memory data exits with 1.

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

Collection continues during pause. The negative number beside the clock counts samples behind live. When the selected sample expires, the cursor follows the oldest retained reading. At the default interval the buffer holds about four minutes. At 250 ms it holds about one minute. Closing the dashboard discards all samples.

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
python3 tools/dashboard.py
```

Python 3.11+ is only used for development checks and measurements. The monitor uses Blood’s standard library and first-party TUI stack. The lockfile pins six packages. Terminal handling uses environment and native-call permissions. See [contributing](CONTRIBUTING.md).

## Roadmap

1. **Live CLI** — complete initial implementation.
2. **Interactive dashboard** — complete with keyboard navigation and scrolling graphs.
3. Opt-in background collector with bounded resource use.
4. Local history and timeline queries.
5. Native graphical viewer.
6. Omarchy theme, keybinding and bar integration.
7. Incident summaries backed by recorded evidence.

Independent experiment, unaffiliated with Omarchy or Blood. [MIT licensed](LICENSE).
