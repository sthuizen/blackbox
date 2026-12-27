# Blackbox

[![Linux checks](https://github.com/sthuizen/blackbox/actions/workflows/test.yml/badge.svg)](https://github.com/sthuizen/blackbox/actions/workflows/test.yml) [![MIT license](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

A small Linux system monitor built for Omarchy in [Blood](https://github.com/anomalyco/blood). The longer-term goal is a desktop flight recorder that can answer “what happened just before my laptop slowed down?”

**Phase 1 ships live readings only.** Run it in a terminal or stream JSON to another tool. It needs no root privileges, makes no network requests, and writes no history. No desktop session or Hyprland dependency is required.

```text
2026-01-01T12:00:00Z  CPU 8%  RAM 4200/15872 MiB  NET RX 31 KiB/s  TX 2 KiB/s  DISK R 0 B/s  W 6 MiB/s
```

This is also a public experiment in AI-assisted development. The [experiment log](EXPERIMENT.md) tracks build times, resource use, compiler feedback and mistakes as the project grows.

## Build and run

Use Linux with procfs and sysfs mounted, Clang 16+ and [Blood 0.0.25](https://github.com/anomalyco/blood/releases/tag/v0.0.25). Blood is pre-alpha. Later toolchains may introduce breaking changes. CI checks Linux x86-64.

```sh
git clone https://github.com/sthuizen/blackbox.git
cd blackbox
blood build --release -o blackbox
./blackbox
./blackbox --watch
./blackbox --interval 250 --count 8 --json
```

To install for your account, run `install -Dm755 blackbox ~/.local/bin/blackbox` with `~/.local/bin` on PATH. Remove that file to uninstall. No service is enabled.

| Option | Behavior |
| --- | --- |
| `--interval MS` | Wait 100–60000 ms between samples. Default 1000. |
| `--count N` | Print N readings, then exit. Default 1. |
| `--watch` | Stream until Ctrl+C. Mutually exclusive with count. |
| `--json` | Print one JSON object per reading. |
| `-h`, `--help` | Show usage. |

The first reading takes one interval because rates require two samples. Add the time spent collecting and printing to estimate the actual period. Invalid arguments exit with 2. Missing required CPU or memory data exits with 1.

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
```

Python 3 is only used for development checks and measurements. The monitor is written in Blood and uses its standard library. See [contributing](CONTRIBUTING.md).

## Roadmap

1. **Live CLI** — complete initial implementation.
2. Keyboard-driven terminal dashboard with scrolling graphs.
3. Opt-in background collector with bounded resource use.
4. Local history and timeline queries.
5. Native graphical viewer.
6. Omarchy theme, keybinding and bar integration.
7. Incident summaries backed by recorded evidence.

Independent experiment, unaffiliated with Omarchy or Blood. [MIT licensed](LICENSE).
