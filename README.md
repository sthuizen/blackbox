# Blackbox

[![Linux checks](https://github.com/sthuizen/blackbox/actions/workflows/test.yml/badge.svg)](https://github.com/sthuizen/blackbox/actions/workflows/test.yml) [![MIT license](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

Blackbox is a local Linux system recorder written in [Blood](https://github.com/anomalyco/blood). Look back at a slowdown, compare CPU, memory, GPU and I/O peaks, and copy a time-stamped incident report. It works without root access or network requests. Recording is opt-in.

**[Download Blackbox 1.0.0-rc.2 for Linux x86-64](https://github.com/sthuizen/blackbox/releases/download/v1.0.0-rc.2/blackbox-1.0.0-rc.2-linux-x86_64.tar.gz)** · [Installation and troubleshooting](docs/INSTALL.md) · [Release notes](https://github.com/sthuizen/blackbox/releases/tag/v1.0.0-rc.2)

This is a testing release. **Stable v1.0 requires a passing 30-day stability test.** That assessment is pending.

## Quick start without building

The same prebuilt archive works on compatible Linux distributions. You need **x86-64 and glibc 2.38 or newer**. Check with `uname -m` and `getconf GNU_LIBC_VERSION`. No Blood toolchain, Git, sudo or package build is needed. There is no ARM or musl binary for this candidate.

In an empty directory, run the following in Bash to download, verify and unpack the executable. Skip the source archives and PKGBUILD.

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

After the checksum says `OK` and the help appears, run `./blackbox --dashboard`. Press **q** to exit. For a short local history trial with no recorder already running, run `./blackbox --record --count 10`, then `./blackbox --report 5`.

[Install for your account, enable recording at login or run without systemd](docs/INSTALL.md#4-optional-per-user-install). The terminal dashboard works independently of Omarchy. The graphical tray below requires the Omarchy shell.

![Blackbox timeline with example CPU activity](docs/timeline.png)

*The viewer running with synthetic data. The palette follows the active Omarchy theme.*

This is also a public experiment in AI-assisted development. The [experiment log](EXPERIMENT.md) tracks build times, resource use, compiler feedback and mistakes as the project grows.

## Command reference

Examples below use `blackbox` after installation. For portable use, substitute `./blackbox` in the extracted directory.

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

## Omarchy tray and graphical controls

From the extracted release directory, run the installer as your normal user. It installs the executable, optional stability tool, systemd user units and local Quickshell plugin, then adds Blackbox to the tray drawer. It does not start or enable recording. Tested on Omarchy 4.6.3 with the Omarchy shell.

```sh
tools/install-omarchy.sh
systemctl --user enable --now blackbox.service
omarchy-shell shell summon sthuizen.blackbox '{}'
```

The second command starts recording now and on subsequent user logins. This is a user service and does not guarantee collection before login or after logout. To start once without enabling future logins, use `systemctl --user start blackbox.service` instead. After upgrading an already running recorder, use `systemctl --user restart blackbox.service`. If the shell still shows an old plugin version after an upgrade, run `omarchy restart shell`.

Open the tray drawer and left-click the Blackbox pulse icon. A red dot indicates recording. When stopped, the pulse is dimmed and the dot disappears. Right-click opens the live terminal dashboard. The tray checks service state when loaded and on hover. The window refreshes every ten seconds while open. To place the icon beside the tray instead of inside the drawer, run `omarchy bar move sthuizen.blackbox --after omarchy.tray`.

- **Timeline** — choose a time range, use the arrows to go back or forward, and click a metric to graph it. Hover to inspect a bucket. Click the graph to hold or release the selection. The newest point can be older than the current time. Check the date above the graph. Window times are local.
- **Incidents** — read flagged minutes for the selected range and copy the plain-text report. Reports use UTC and identify observed peaks, including peaks in different metrics that may have occurred at different seconds.
- **Settings** — edit sampling interval, saved minute retention and the CPU/RAM/GPU percentage threshold. Save applies settings without restarting the recorder. Start at login changes the systemd enablement immediately. Start/Stop recording controls the current session separately.

- **Processes** — click a spike on Timeline to hold it, then open Processes. Switch between CPU and RAM to inspect each peak. Recent covers the current and previous minute. The Settings switches show On or Off and take effect immediately.

![Blackbox recorder settings](docs/settings.png)

For an optional hotkey, first check `omarchy menu keybindings --print`. If Super+B is free, add this line to `~/.config/hypr/bindings.lua` and check `hyprctl configerrors` after reloading.

```lua
o.bind("SUPER + B", "Blackbox", { panel = "sthuizen.blackbox" })
```

To hide the widget, run `omarchy plugin disable sthuizen.blackbox`. Disabling the plugin does not stop the recorder. Remove the optional binding if it is no longer needed.

## Archive and incident queries

```sh
blackbox --settings
blackbox --configure 1000 7 90
blackbox --timeline 60
blackbox --timeline 60 60
blackbox --report 1440
blackbox --report 60 60 > previous-hour.txt
```

`--configure` takes milliseconds (100–60000), days (1–30), then threshold percent (1–100). The example shows the defaults. Settings live in `settings.json`. The writer checks for changes about once per second between samples. An explicit `--interval` overrides the saved interval. Lowering retention prunes older minutes on the next successful archive update. Increasing it cannot recover deleted rows.

Queries take a window of 1–43200 minutes and an optional offset of 0–43200 minutes back from now. The current minute counts toward the window. `--timeline` returns a JSON array sorted by UTC minute, with up to 241 time buckets aligned to the Unix epoch. The bucket width is the requested minutes divided by 240, rounded up. Edge buckets can be partial. Each value is the peak over its bucket. Missing buckets represent gaps. A value of -1 means the sensor or counter was unavailable.

| Field | Meaning |
| --- | --- |
| `minute` | UTC minutes since 1970-01-01, at the start of the bucket |
| `cpu`, `ram`, `gpu` | Utilization in whole percent. GPU uses the first available DRM gpu_busy_percent sensor. |
| `temp` | CPU temperature in °C from k10temp or coretemp temp1_input |
| `power` | First battery's power magnitude in mW, from power_now or current × voltage. This is not wall power. |
| `rx`, `tx`, `rd`, `wr` | Network receive/send and disk read/write in bytes per second |

`--report` examines individual minutes before downsampling. It flags CPU, RAM or GPU at or above the configured threshold, CPU temperatures of at least 90°C, and disk reads or writes of at least 100 MiB/s. It counts all flagged minutes and prints the first 500. These are configurable diagnostics and fixed heuristics, not causal attribution. Incident reports remain aggregate even with process history enabled.

## One-second incident captures

Open **Incidents → Captures** to review sustained incidents and manual captures. Choose **Capture now** to mark an event without changing alert settings or sending a notification. After the sampler has been running for one minute, it can preserve 60 seconds before a trigger, the trigger second and 60 seconds afterward. Choose a row to replay. Use **Refresh** to see additional readings while the window is filling.

![One-second replay using synthetic readings](docs/capture.png)

Install the user units with the Omarchy or Linux installer, start the main recorder, then enable the optional capture service.

```sh
systemctl --user enable --now blackbox-capture.service
blackbox --captures
stamp=$(blackbox --capture-now)
# Allow about 65 seconds for the full follow-up period
blackbox --capture "$stamp"
```

The service follows the main recorder. To disable this sampler alone, use `systemctl --user disable --now blackbox-capture.service`. Saved windows remain readable. Without systemd, run `blackbox --capture-record` alongside the main recorder. An optional positive count ends the sampler after that many iterations.

The sampler independently measures CPU, RAM, GPU, CPU temperature, battery power, network and disk rates at a nominal 1 Hz, regardless of the main interval. It keeps a rolling buffer of up to 130 samples in memory. About every three seconds it checks for new sustained incident timestamps and writes matching data to `captures.sqlite`. Desktop notifications can stay off. The trigger is when the hold condition was met, which can be later than the start of a slowdown. Anomaly queries, test notifications and past boot records do not trigger captures.

The two samplers can observe slightly different peaks. A cold start, suspension, clock adjustment, service interruption or unavailable sensor may leave gaps. Capture cannot reconstruct earlier samples it never saw. **1×** advances one second per second. **Inspect minute** opens the corresponding minute archive for process investigation. The HTML, CSV and JSON export panel uses minute history. Use `--capture UNIX_SECOND` for detailed JSON.

`--captures` returns the latest 128 retained trigger seconds, newest first. The manual flag is 1 for a manual request and 0 for a sustained incident. Triggers in the same second share a marker, with the sustained incident taking priority. Overlapping captures share sample rows. Each sample carries a Unix second, percentages, temperature in °C, battery power in mW and rates in bytes per second. Missing metrics use -1. Missing seconds are absent from JSON and blank in replay. The database stores aggregate readings and trigger times only. Precise timestamps can reveal activity patterns. Review this JSON before sharing.

The worker prunes to the configured retention period and 128 most recent triggers about once a minute. Stop the service before deleting `captures.sqlite` and any SQLite sidecars. Leave `capture.lock` in place while running. The stability observer measures the worker separately.

## Redactable diagnostic exports

Select a time range in **Incidents → Export**, or open **Replay → Export** to use the replay window. Choose HTML for an offline report, CSV for a spreadsheet or JSON for scripts. The preview shows the selected columns and the first row. **Save file** writes a new local file. **Open folder** reveals its location. Blackbox never uploads reports.

![Export settings and first-row preview with synthetic data](docs/export.png)

[Download a synthetic HTML example](docs/example.html) and open it in a browser. It contains no scripts or external resources.

The default report contains relative minutes, bucket length, the number of sustained incidents and independent peak percentages for CPU, RAM and GPU. Each new export starts with optional fields off. Review the entire saved file before sharing. Activity patterns can identify a workload even without timestamps. The preview fixes the time range, but the recorder can update an in-progress minute before saving.

| Optional data | CLI flag | Fields added |
| --- | --- | --- |
| Absolute time | `--utc` | UTC start of each bucket |
| Disk | `--disk` | Peak read and write bytes per second |
| Network | `--network` | Peak received and sent bytes per second |
| Sensors | `--sensors` | CPU temperature in °C and battery power in mW |
| Application names | `--apps` | First listed executable at each minute's CPU and RAM peaks, when available |

Application names are limited to windows of at most 24 hours. They require existing process history and can reveal sensitive activity. Names are validated and prefixed with `app:` to prevent spreadsheet formula interpretation. No option exports PIDs, command lines, full paths, network endpoints, journal messages or incident text. The separate **Copy report** feature still copies its original UTC text.

```sh
blackbox --export html 60 --preview
blackbox --export html 60 --save
blackbox --export csv 60 60 --disk --save
blackbox --export json 360 --network --sensors --save
```

Specify 1–43,200 minutes. An optional offset ends the range that many minutes ago. Window plus offset cannot exceed 43,200 minutes. Alternatively, use `--until UNIX_MINUTE` to pin the inclusive end within the last 30 days. The report uses only available retained history. A range with no rows returns exit code 1. Invalid options return 2.

Without `--save` the CLI writes to standard output. Shell redirection uses your shell's permissions. With `--save` it prints the new path under `$XDG_STATE_HOME/blackbox/exports/` (default `~/.local/state/blackbox/exports/`). The directory is owner-only, and new files use mode 0600. Existing files are never overwritten. Saved reports remain until you delete them, independent of archive retention.

Each report has at most 1,440 rows. Buckets start at the requested window's first minute, with width rounded up to a whole number of minutes. A 30-day request uses 30-minute buckets. Empty buckets are omitted, so offsets can skip. The last bucket can be shorter. Incident counts reflect the retained sustained event log. JSON uses schema 1 with `minutes` and `rows`. Missing values appear as null in JSON, blank cells in CSV and dashes in HTML.

## Timeline zoom and incident replay

On **Timeline**, scroll over the chart to zoom around the pointer, drag horizontally to select an interval or use **− / +**. The buttons zoom around a held point or the center. Windows range from five minutes to 30 days, subject to retention. Zoom freezes the end time. Choose **Now** to follow new data again.

Click a bar to hold it and choose **Replay**. Without a selection, Replay opens the latest available bucket. For a multi-minute bucket, Blackbox looks up the selected metric's highest minute, preferring the latest tie. If the metric is missing throughout the bucket, focus stays at the bucket start. You can also select an anomaly to hold it on Timeline, or click a timestamped line in **Incidents** or **Alerts** and choose **Replay**.

![Nine synchronized replay charts with synthetic activity and a recording gap](docs/replay.png)

- Playback starts paused up to five minutes before focus. Press **Play** to advance one recorded minute per second at 1×. Choose 2× or 4× for faster review. Pause, step with the arrows, drag on any row or move the slider to inspect a specific minute.
- **Focus** jumps back to the selected event. Change the context from ±5 to ±120 minutes. Tick marks show sustained incidents. The dim line marks focus and the bright line indicates playback. Choose **Inspect minute** to hold a recorded frame on Timeline, then open Processes for available process history.
- All nine rows share a time axis. CPU, RAM and GPU use 0–100%. Other rows scale to their own visible peak. Read the numbers on the right to compare values. Blank minutes stay blank. The archive stores independent minute peaks, which can occur at different seconds. The current minute may be incomplete.

The CLI takes a Unix minute and optional radius, metric and bucket width. For example, replay the ten minutes on either side of a point half an hour ago, or locate the busiest disk write minute in a six-minute bucket.

```sh
minute=$(( $(date +%s) / 60 - 30 ))
blackbox --replay "$minute"
blackbox --replay "$minute" 20 wr 6
```

Radius is 1–120 minutes (default 10). Metric defaults to `cpu` and accepts `ram`, `gpu`, `temp`, `power`, `rx`, `tx`, `rd` or `wr`. Width is 1–180 minutes (default 1). JSON includes inclusive `first` and `last`, `focus`, the number of recorded minutes, and up to 241 ordered frames. A null frame means no sample. A -1 metric means unavailable. The `markers` array lists distinct incident minutes without message text. Playback reads the existing SQLite archive on demand and requires no extra daemon.

## Anomalies and local baselines

Open **Incidents → Anomalies**. Choose 15 minutes, one hour, six hours or one day. The arrows move between windows. Select an event to hold the peak minute on Timeline, then open Processes to investigate. **Baselines** shows sample counts, medians, 95th percentiles, thresholds and flagged minutes. The view checks for a new minute while open. It leaves existing incident thresholds and desktop notifications unchanged.

![Synthetic examples of unusual peaks and their local baselines](docs/anomalies.png)

```sh
blackbox --anomalies          # last 60 completed minutes
blackbox --anomalies 360      # last six hours
blackbox --anomalies 60 60    # previous hour
```

The CLI reads the existing minute archive on demand and prints JSON. The window is 1–1,440 minutes. Window plus offset is limited to 43,200 minutes. Times are Unix minutes. The current minute is always excluded. No extra recorder, model, service, network access or data file is required.

Each of nine metrics uses its own valid minute peaks in the 24 hours immediately **before** the selected window. The window under review cannot influence its reference. A metric needs 60 valid earlier minutes and at least one observation in the window. Gaps and unavailable sensors are skipped. If history is short, try a smaller window. With one-day retention a full-day review will lack earlier samples.

A high peak must exceed the nearest-rank 95th percentile and reach the median plus the greater of six median absolute deviations (MAD) and a minimum rise. Even-sized medians round down. The minimum rises are 15 percentage points for CPU and GPU, 5 points for RAM, 8 °C for temperature, 5 W for battery power, 1 MiB/s for either network direction and 10 MiB/s for disk reads or writes. These are initial heuristics. A change in workload or sampling interval can shift the results. A familiar heavy workload may never cross the threshold.

Consecutive flagged minutes for one metric form one event. Missing minutes break the run. Tied peaks use the latest minute. The report includes the newest 200 events, the full event count and per-metric counts. A threshold of -1 indicates insufficient baseline data. Raw values use percent, °C, mW and bytes per second. The detector looks for high activity only. An event can reflect normal work, and a minute peak does not establish sustained use or a cause.

## Boot and service analysis

Open **Boot** in the tray viewer. Choose **System** for boot timing or **User session** for the current user manager. The page queries local systemd data on entry, when changing managers and on **Refresh** or **Ctrl+R**. It works with recording stopped. It never starts, stops or enables the services being inspected.

![Startup chart showing overlapping synthetic service activations](docs/boot.png)

- **Startup** ranks the latest service activations that began between manager startup and completion. Each bar starts at the service's offset from userspace start and ends when it became active. Hover over a name for the full ID, unit file state and start offset. A dash indicates missing timing. Services run in parallel, so adding the durations overstates the elapsed time. A long bar alone cannot establish a boot blocker.
- **Failures / restarts** includes failed units, unsuccessful results and nonzero restart counts. A skipped execution condition alone is excluded. Counts may reset when systemd unloads a unit. **All services** includes later activations and inactive services the manager still knows about. Filter either list by service name.
- **Recent boots** reads up to 12 visible system startup completion records from the journal, newest first. Compare kernel, initrd and userspace times here. The current measured boot can additionally include firmware and loader time. Missing stages contribute nothing to the displayed sum. Earlier records can be unavailable due to journal rotation, permissions or volatile storage.

The default target time is relative to the start of the selected manager. A user manager may already be running when you log in. Neither target completion nor service activation measures when a desktop application is ready for input. See [systemd timing limitations](https://man7.org/linux/man-pages/man1/systemd-analyze.1.html) and the [systemd startup journal fields](https://github.com/systemd/systemd/blob/main/src/core/manager.c).

```sh
blackbox --boot                 # system manager and recent boot history
blackbox --boot user            # current user manager
blackbox --boot system | jq '.services[] | select(.startup)'  # optional jq
```

JSON durations use microseconds. `begin_us` and `started_us` are monotonic timestamps. Missing stage times use zero and missing service durations use null. History `at` uses Unix seconds. The CLI queries `systemctl show` and optionally `journalctl` as the current user. Missing service data sets `available` to false. Results are capped at 1,024 services, with `limited` set on truncation. Individual commands have a three-second timeout and responses over 2 MiB are discarded. Service snapshots and boot records are never saved by Blackbox. Unit names can identify applications or instances, so review JSON before sharing.

## Per-process disk and TCP activity

Open **Processes → Disk & TCP** in the tray viewer. Choose **Live** for a one-second measurement, refreshed every ten seconds while open. To investigate a spike, hold it on the Timeline before opening Processes, or choose 1h, 6h, 24h or 7d and page back. Switch between Disk and TCP to see when each peaked. Select a column to sort the displayed processes.

![TCP peak with synthetic process names and rates](docs/activity.png)

Enable **Record process history** in Settings or use the first command below. This also enables CPU and RAM process history. Install the user units with the Omarchy installer or `tools/install-linux.sh`. The additional service is optional and requires the main service to be active.

```sh
blackbox --process-monitor on
blackbox --io                     # live JSON, no archive required
systemctl --user enable --now blackbox-io.service
# Allow about ten seconds for the first interval
blackbox --io-history             # most recent 60 minutes
blackbox --io-history 60 60       # previous hour
```

Stop only the background I/O sampler with `systemctl --user disable --now blackbox-io.service`. Outside systemd, run `blackbox --io-record` in the foreground. Optional arguments are the interval in milliseconds (250–60000, default 10000) and a positive interval count. Live `--io` accepts just the interval. Turning off process history disables new process measurements. Saved history remains readable.

Live results list up to 20 active processes by combined bytes per second. For each minute, `io.sqlite` saves up to five leaders at the highest observed combined disk rate and separately at the highest TCP rate. A history query returns those two peaks across the selected range. Their times can differ. The total includes matched processes outside the list. These rates cannot establish how many bytes a program transferred over an hour. The range plus offset cannot exceed 10,080 minutes. The worker prunes to the shorter of seven days and configured retention. Keep `io.lock` in place while recording.

- Disk uses [Linux process storage counters](https://man7.org/linux/man-pages/man5/proc_pid_io.5.html). Cached reads may be invisible. Buffered or cancelled writes and waited-for children can affect attribution.
- TCP uses [ss from iproute2](https://man7.org/linux/man-pages/man8/ss.8.html) and readable process file descriptors. Only established sockets matched across both scans count. Loopback can appear at both ends. Short connections can be missed, and UDP and QUIC are excluded. Missing `ss` leaves disk monitoring available. Endpoint addresses, ports and socket identifiers are never archived.
- No root privileges are required. Blackbox checks user IDs, PID start times and executable names. It skips inaccessible tasks and sockets shared across visible processes. A scan checks up to 4,096 eligible processes and 65,536 descriptors. The limited flag warns of detected omissions. Even without a warning, these totals cover only visible, matched activity and can differ from device and interface graphs.

## Hardware monitoring

Open **Hardware → Overview** in the Omarchy viewer for current fan speed, GPU load, temperatures, video memory, processor cooling and battery health. A card selector appears when multiple DRM devices are found. The history chart combines devices, using the highest observed GPU load, GPU temperature and VRAM percentage independently. Hover over bars for values. Choose 1h, 24h or 7d. Gaps and dashes indicate unavailable measurements.

Choose **Fan** for RPM bars with CPU and GPU temperature lines. Hover to compare all three peaks in the same time bucket. RPM and °C have independent scales starting at zero. Peaks can come from different samples within a bucket.

![Fan RPM bars and CPU and GPU temperature lines with synthetic readings](docs/fan.png)

Blackbox reads the fastest available `/sys/class/hwmon/hwmon*/fan*_input` in RPM at each hardware sample, without elevated privileges or fan control. Live JSON uses `thermal.fan_rpm` and history uses `fan_rpm`. Zero means stopped. Missing sensors and history before RC2 show a dash (-1 in JSON). The separate fans table follows the same retention as other hardware readings.

![Hardware overview using synthetic sensor readings and a thermal marker](docs/hardware.png)

The standalone CLI uses the same Linux interfaces. No root privileges are required.

```sh
blackbox --hardware
blackbox --gpu-processes
blackbox --hardware-sample
blackbox --hardware-history 1440
```

The first two commands are read-only. The third stores one sample. For automatic history, run either installer and enable the optional hardware timer alongside the recorder.

```sh
systemctl --user enable --now blackbox-hardware.timer
systemctl --user list-timers blackbox-hardware.timer
# Stop hardware history without stopping the main recorder
systemctl --user disable --now blackbox-hardware.timer
```

The timer checks every 30 seconds and samples only while the Blackbox recorder service is active. Outside systemd, schedule `blackbox --hardware-sample` with your preferred scheduler. History starts with the first write. `hardware.sqlite` holds one row per minute, follows the existing history retention setting and is pruned on writes. The stability observer tracks its size. The CPU measurement for the main recorder excludes the separate sampler.

### Interpreting the readings

- **GPU and VRAM.** Up to 16 DRM cards are listed. Device memory is returned in bytes. The UI displays MiB and separates VRAM from the graphics translation table (GTT) pool. On integrated graphics a small VRAM pool may coexist with substantial shared system memory. High VRAM occupancy alone does not establish memory pressure. The collector uses [Linux AMDGPU attributes](https://docs.kernel.org/gpu/amdgpu/thermal.html) where exposed. There is no proprietary NVIDIA or vendor tool fallback.
- **GPU processes.** Turn on Record process history in Settings to allow this live view. Blackbox samples [DRM fdinfo](https://docs.kernel.org/gpu/drm-usage-stats.html) twice about 300 ms apart for accessible processes with matching user IDs. It checks PID start times and deduplicates descriptors per client and process. Up to 20 processes are ranked by engine activity, then VRAM. Engine time is summed across concurrent engines, so 100% represents one fully occupied engine. Resident VRAM is preferred, falling back to reported VRAM allocation. Shared memory can appear under several PIDs. The scan is bounded to 65,536 descriptors and 1,024 probes. Process names and per-process GPU readings are never written to the hardware archive.
- **Thermal signals.** The sampler checks increases in CPU package 0 and summed logical CPU core throttle counters when available. Reboots, counter resets and gaps longer than 120 seconds invalidate the affected comparisons. For AMD MP1 13.0.4 with a 120-byte GPU metrics v2.1 table it also decodes the [firmware thermal flags](https://github.com/torvalds/linux/blob/master/drivers/gpu/drm/amd/pm/swsmu/inc/pmfw_if/smu13_driver_if_v13_0_4.h) using the [kernel layout](https://github.com/torvalds/linux/blob/v6.12/drivers/gpu/drm/amd/include/kgd_pp_interface.h). The returned mask uses 1 for core, 2 for graphics and 4 for SoC. Electrical limits and PROCHOT bits are excluded. A new positive observation creates a local incident under Alerts. Top markers show affected time buckets. Short events between samples can be missed. [Processor cooling state](https://docs.kernel.org/driver-api/thermal/sysfs-api.html) is shown separately. A hot sensor or cooling request alone cannot confirm throttling.
- **Battery.** The first BAT device supplies [Linux power supply fields](https://docs.kernel.org/power/power_supply_class.html). Health is full capacity divided by design capacity using a matched pair in µWh or µAh. The estimate can exceed 100% due to calibration. Charge is the current state of charge. Power is measured directly or estimated from current and voltage. Remaining minutes are a rough estimate during discharge using the current rate. Firmware may omit cycle count, capacity or power.
- **JSON.** A numeric -1 means unavailable. `engine_bp`, `vram_bp` and `health_bp` use hundredths of one percent. `--hardware-history [MINUTES]` accepts 1–43200 minutes and defaults to 1440. Each row contains the UTC bucket start, peak GPU load, VRAM percentage, CPU and GPU temperatures, processor cooling state and throttle evidence. Battery readings use the last sample per minute, then lowest available charge and highest reported health per bucket. A throttle value of 1 means detected, 0 means no positive signal in available observations and -1 means no usable evidence.

## Crash and OOM investigation

The **Crashes** tab reads the last 24 hours of visible crash and out-of-memory (OOM) records and a separate previous-boot check. Select an event to see up to five preceding minutes. **Refresh** repeats the journal query. **Copy report** copies the preview. Opening the tab does not launch an agent.

![Blackbox crash evidence with synthetic data and confirmation before sharing](docs/crashes.png)

### Standalone Linux

Run these commands from the extracted release directory with `~/.local/bin` on PATH. The installer copies the binary and, where systemctl is present, optional user units. No service is enabled by the installer.

```sh
tools/install-linux.sh
blackbox --integration
blackbox --crashes 1440
blackbox --evidence "$(date +%s)" 5
```

Use `blackbox --evidence UNIX_SECONDS [MINUTES [PID]]` with the event's `at` and optional `pid` from the JSON listing. The lookback accepts 1–60 minutes. The event minute is excluded so peaks recorded later in that minute cannot contaminate the result. Each returned minute contains independent maxima. `warnings` counts visible warning-or-higher journal entries from the first minute through the event second, capped at 51. A value of -1 indicates a failed query. No journal text or core dump is attached. When process monitoring is on, a PID query can include matching top-five samples. PID reuse, restarts, missing sensors and gaps limit attribution.

`--crashes` accepts 1–43200 minutes and examines up to 200 recent structured journal matches before filtering by user. It recognizes systemd-coredump, systemd-oomd and systemd unit OOM events, excluding parent slice OOM notifications. It may miss plain kernel messages, inaccessible records and crashes without journal entries. Only process monitoring enables executable basenames. The listing uses Unix seconds for event time and journal delivery time. A delayed dump can refer to an earlier event.

`previous_boot` uses the previous boot's last visible log timestamp. A shutdown marker indicates a shutdown request. An absent marker flags a possible interruption, which can also result from log rotation or insufficient access. Null means the previous boot could not be checked. No elevated privileges are requested. The journal features require systemd's journalctl. Without it, the recorder and historical evidence queries still work.

For optional standalone desktop notifications, install notify-send and start the user timer on a desktop with a notification daemon.

```sh
systemctl --user enable --now blackbox-crashes.timer
systemctl --user list-timers blackbox-crashes.timer
# Stop later
systemctl --user disable --now blackbox-crashes.timer
```

The timer runs `--check-crashes` about every 30 seconds. The first check establishes a baseline. Later checks send at most one generic count per poll. After gaps over three minutes, checks reset the baseline to avoid replaying stale notifications. Only a timestamp is saved in `crash-check`. This timer is independent of the resource alerts and optional stability observer.

### Omarchy integration

`blackbox --integration` shows the configured mode, effective route and whether the native watcher is active. Use `blackbox --integration auto` to restore automatic detection. The preference lives in the Blackbox state directory.

| Mode | Behavior |
| --- | --- |
| `auto` | Prefer Omarchy if its watcher is active or its packaged crash diagnosis command is installed. Otherwise use standalone mode. |
| `omarchy` | Offer the Omarchy agent handoff and suppress standalone notifications. |
| `standalone` | Hide the agent action. Allow standalone polling only while the native watcher is inactive. |
| `off` | Keep local investigation available and suppress both Blackbox integrations. |

These modes do not enable or disable native services. Leave the optional standalone timer disabled on Omarchy. The native crash notification continues to open Omarchy's own workflow. To include Blackbox evidence, open **Crashes → Diagnose with Omarchy**, review the exact preview, then choose **Share preview** or **Cancel**. The plugin invokes the Omarchy agent picker with a prompt referring to the native crash diagnosis skill for application crashes. No packaged skill or watcher is modified.

The prompt includes the event type, time, PID and signal where applicable, numeric evidence and diagnostic instructions. It excludes executable names, paths, command lines and raw journal messages. A remote agent may receive the preview and an agent may have separate access to local tools. Check the provider and its permissions before sharing.

## Sustained incidents and desktop alerts

Open **Alerts** to see the last 24 hours of sustained incidents. Set the hold time and notification cooldown, toggle desktop delivery and click **Save alerts**. **Test notification** sends one test even when desktop alerts are off. It does not add an event.

![Alerts tab with synthetic data](docs/alerts.png)

```sh
blackbox --alerts
blackbox --alerts on 10 300
blackbox --test-alert
blackbox --incidents 1440
blackbox --alerts off
```

The recorder automatically logs sustained resource pressure. Desktop notifications default to off. Optional delivery needs `notify-send` (libnotify) and a running desktop notification service. On Omarchy this uses the existing notification daemon. Crash and OOM handling stays with Omarchy. The recorder passes only numeric resource evidence and fixed labels to the notification helper. No process identities are included.

The CPU, RAM and GPU threshold comes from Settings (90% by default). CPU temperature uses 90°C. Disk reads and writes each use 100 MiB/s. The recorder checks each metric independently at each sample. The first high reading starts a timer. The first reading still high after the hold time (1–3600 seconds, default 10) records one event. A lower or missing reading rearms that metric. Events at the same sample are combined. A recorder restart, a threshold or hold change, a backward clock jump or a gap exceeding three sample intervals plus one second resets pending streaks. Choose an interval shorter than the hold time for finer detection.

The global desktop cooldown (10–86400 seconds, default 300) suppresses extra notifications, including retries after failed delivery. It resets when the recorder restarts. Local events still accumulate. A stalled notification helper can delay one reading by up to about a second. Settings are saved in `alerts.json`. Omitting both times preserves the existing policy.

`--incidents [MINUTES]` prints the newest 200 matching events in UTC, defaulting to 1440 minutes (range 1–43200). The recorder keeps up to 2,048 events in `history.sqlite`, also subject to history retention. Events start when the upgraded recorder runs. **Incidents** and `--report` still show individual flagged minute peaks, including short spikes that never triggered an alert.

## Process history

Turn on **Settings → Record process history** or use the CLI. New installations default to off. The recorder must be running for new snapshots to appear. Allow a sampling interval plus about ten seconds for the first write. Earlier aggregate history cannot be backfilled.

```sh
blackbox --process-monitor on
blackbox --process-monitor
blackbox --processes
blackbox --processes "$(( $(date +%s) / 60 - 59 ))" 60
```

![Processes at a CPU peak with synthetic data](docs/processes.png)

The last command queries the hour ending in the current minute. Supply a Unix minute and optionally a range of 1–180 minutes. The default is the current minute alone. JSON contains independent `cpu` and `ram` snapshots or null when unavailable. Each has a system percentage (`score`), Unix milliseconds (`stamp`) and up to five rows at that peak. A tie favors the latest sample. CPU leaders require positive usage. RAM leaders are ranked by resident memory (`rss_kib`), which can include shared pages. CPU is user plus system ticks as a share of whole-machine capacity in hundredths of a percent (`cpu_bp`, -1 for unknown). Compare PID and time together because Linux reuses PIDs.

Blackbox scans up to 4,096 eligible processes at a time, checking real and effective user IDs and process start ticks. It skips inaccessible processes. Scans run at recorder intervals at least a second apart, plus the final sample of finite captures. At subsecond intervals the CPU share spans multiple readings and the process peak can miss a brief aggregate spike. Short-lived tasks and work under other users may be absent. A high rank alone cannot establish cause.

`blackbox --process-monitor off` stops new collection at the next sample. Existing snapshots remain local in `processes.sqlite`, separate from raw logs and reports. While running, the recorder prunes to the shorter of configured retention and seven days, at most 20,160 peak rows at steady state. To clear them immediately, stop the recorder, close the viewer and remove that database and its sidecars. The private directory also contains the `process-monitor` preference.

### Historical process explorer

Open **Processes → History** or click an executable name in a peak list. Selecting a name opens the hour ending at that snapshot. Select **Compare with…** for a second executable, switch between CPU and RSS, and hover over the bars for peak values and local times. Both series share a scale. Choose 1h, 6h, 24h or 7d, use the arrows for earlier or later windows, or return to **Now**. The counts show distinct minutes observed out of minutes requested.

![Two synthetic executables on a shared CPU scale, with a gap in the middle](docs/explorer.png)

The explorer reads the existing top-five snapshots. Each bar is the largest observed single-process value for that executable name across both peak lists in the time bucket. Different PIDs, restarts and unrelated programs with the same basename are grouped. CPU and RSS peaks can come from different processes or minutes. Missing bars mean no observation for that metric. They cannot establish inactivity. Earlier spikes outside the saved snapshots cannot be reconstructed.

The same read-only query works without Omarchy. The last example uses synthetic executable names.

```sh
blackbox --explore 60
blackbox --explore 360 360
blackbox --explore 1440 0 render-demo build-worker
```

Pass 1–10080 minutes, an optional offset in minutes back from now, then up to two distinct executable names to prioritize if observed. The total of duration and offset must fit seven days. JSON includes inclusive Unix minutes `first` and `last`, bucket width `step`, and up to 24 apps ranked by observed minutes with requested names first. Anonymous entries are omitted. Each app contains `seen`, `last`, peak `cpu_bp` and `rss_kib`, and up to 180 sparse points. Each point gives the bucket start and the source minutes for CPU and RSS. A CPU value and minute of -1 indicate an unknown delta. Treat output as private because it contains executable names.

## Stability experiment

The optional Python 3.11+ observer runs separately from the Blood recorder. The Omarchy installer copies it and both user units. On other systemd desktops install `tools/blackbox-stability` in `~/.local/bin` and both `systemd/blackbox-stability.*` files in `~/.config/systemd/user`, then run `systemctl --user daemon-reload`. With Blackbox installed in `~/.local/bin`, run

```sh
systemctl --user enable --now blackbox-stability.timer
systemctl --user start blackbox-stability.service
blackbox-stability
```

The observer measures I/O and capture service RSS, CPU and archive sizes separately from the main recorder. Every five minutes the observer checks service state, invocation changes, systemd restart count, RSS, CPU as a percentage of one core, archive sizes, raw sample gaps and end-to-end 24-hour timeline query latency. CPU needs two checks of the same invocation. It keeps up to 10,000 observations locally under `stability/checks.sqlite` and saves `24h.json`, `72h.json`, `168h.json` and `720h.json` once each at the first check past those elapsed times. No process lists or query output are saved by the observer. Run `blackbox-stability` for the rolling summary. Disable with `systemctl --user disable --now blackbox-stability.timer`.

Sleep, logout, clock changes and intentional stops can create gaps. Compare observer and sample gaps before diagnosing a crash. The observer reads at most 15 minutes of recent timestamps from bounded log tails. It can miss short outages and cannot reconstruct missing data.

### Interpreting the stability experiment

`blackbox-stability` evaluates the latest uninterrupted recorder invocation over about six hours. It compares three two-hour RSS medians, requiring at least 20 observations per window. A gap over ten minutes, a restart or missing RSS breaks continuity. A strictly rising series with at least 1 MiB and 10% total growth returns `investigate_growth`. Caches and workload changes can also cause growth. Inspect the trend before diagnosing a leak. The other outcomes are `insufficient_data` and `below_growth_threshold`.

## Background recorder

Try a short capture without installing a service. This writes to the same local history used by the service. Only one writer is allowed per state directory.

```sh
blackbox --record --count 10
blackbox --recorded
blackbox --recorded --count 10 --json
blackbox --recorded --dashboard
```

### Run at login with systemd

Run the installer from the extracted directory. Skip the installer if you have already installed the user units. The enable command starts recording now and at login. For a one-off session use `systemctl --user start blackbox.service`.

```sh
tools/install-linux.sh
systemctl --user enable --now blackbox.service
systemctl --user status blackbox.service
```

The recorder samples once per second by default. It runs under your user manager, independently of the terminal. It restarts five seconds after a failure, subject to systemd start limits. Exit 3 indicates another writer and suppresses restart. Inspect errors with `journalctl --user -u blackbox.service -n 30`. Stop recording and disable future starts with `systemctl --user disable --now blackbox.service`. This preserves saved data. To uninstall, remove the unit and executable after stopping, then run `systemctl --user daemon-reload`.

### Reading saved data

`--recorded` shows the last available reading, even if the recorder is stopped. Add `--count 1` through `--count 240` for the most recent N in chronological order. With no readable data the command exits 1. In `--recorded --dashboard`, **SAVED** means the viewer follows the files. Check the UTC date and time to judge freshness. The dashboard waits for data if the recorder has not started. Its interval controls polling only. Gaps between sessions are not filled. Use the regular `--dashboard` for independent live sampling.

### Storage and privacy

Blackbox records UTC timestamps, sample durations and aggregate CPU, RAM, disk and network counters. Optional process history also stores executable basenames, PIDs, CPU, RSS and optional disk and TCP rates. Executable names can reveal which apps you use. Arguments, full paths, window titles and network payloads are excluded. Activity patterns may still reveal when you use your computer.

Files live in `$XDG_STATE_HOME/blackbox`, falling back to `~/.local/state/blackbox`. The recorder service uses a private directory (0700) and umask 0077. A kernel lock on `writer.lock` prevents duplicate writers. Leave that file in place while recording. To clear history, stop the recorder and remove `current.jsonl` and `previous.jsonl` from this directory.

Each segment holds up to 8 MiB of newline-delimited JSON. Rotation replaces the previous segment, keeping at most 16 MiB of log data. At one sample per second, the measured average record size suggests roughly 13–26 hours of history after the first rotation. Actual retention depends on record size and cadence. The viewer reads bounded tails and skips malformed rows. For older data, inspect the files directly. The raw files and the SQLite archive have independent retention limits.

The writer requests a data flush about every 30 seconds, on rotation and on the last sample of a finite run. A crash can lose recent data. The reader ignores incomplete final records, and a restarted writer trims an unfinished suffix. This is a diagnostic log, not a durable audit trail.

The additional `history.sqlite` archive keeps one peak row per UTC minute for seven days by default. It is outside the 16 MiB raw log limit. The recorder saves the first reading in each minute, updates about every ten seconds and finalizes at the next minute boundary or finite capture end. An abrupt stop can lose the latest peak update. The archive starts with new samples after upgrading. Existing raw files remain readable. Archive errors go to the service journal and raw recording can continue.

To remove all collected history, stop the recorder, capture service, I/O service, hardware timer and stability timer and close the viewer first. In the Blackbox state directory remove the two JSONL files and the `stability/` directory, `processes.sqlite`, `io.sqlite`, `captures.sqlite`, `hardware.sqlite` and `history.sqlite` together with any associated `-wal` and `-shm` files. Remove any saved reports under `exports/` separately. Keep `settings.json` to preserve preferences.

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

These source-build instructions are for contributors. For regular use, follow the [prebuilt installation guide](docs/INSTALL.md).

### Build from source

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

### Development checks

```sh
blood test
blood check
blood lint
blood build --release -o blackbox
python3 tools/smoke.py
python3 tools/recorder.py
python3 tools/processes.py
python3 tools/io_activity.py
python3 tools/boot.py
python3 tools/anomalies.py
python3 tools/replay.py
python3 tools/exports.py
python3 tools/captures.py
python3 tools/recovery.py
python3 tools/stress.py  # add --extended for eight readers over 30 seconds
python3 tools/explorer.py
python3 tools/stability.py
python3 tools/dashboard.py
python3 tools/archive.py
python3 tools/alerts.py
python3 tools/crashes.py
python3 tools/hardware.py
python3 tools/plugin.py
# On Omarchy with Quickshell
tools/test-plugin.sh
```

Python 3.11+ is used for development checks and the optional stability experiment. The monitor uses Blood’s standard library and first-party TUI stack. The lockfile pins nine packages, including Blood’s SQL and SQLite implementations. The graphical plugin uses Qt Quick and Quickshell. The offscreen GUI test uses QtTest, a mock service manager and temporary state. Terminal handling uses environment and native-call permissions. See [contributing](CONTRIBUTING.md).

### Private state and archive recovery

Keep the Blackbox state directory private (mode 0700). Blackbox checks the directory, SQLite database and journal, WAL and shared-memory paths before opening an archive. Linked or nonregular database files are rejected. Preference and consent reads accept only single-link regular files up to 4 KiB. An unreadable process-monitor flag leaves process monitoring off. These checks assume a trusted user account and parent directories. They cannot prevent another program running as you from changing paths between a check and SQLite opening them.

If the recorder reports an unavailable archive, raw recording can continue while historical queries fail. Check free space and directory permissions first. For suspected corruption, close the viewer and stop all Blackbox writers and timers before making a private copy of the entire state directory, including SQLite companion files. Preserve that copy. Restore a consistent known-good backup with its matching companion files in a separate directory and verify it before resuming recording. Blackbox does not automatically replace damaged history.

## Roadmap

See the [phase-by-phase roadmap](ROADMAP.md) for resource alerts, standalone Linux diagnostics, integration with Omarchy’s crash watcher and optional AI troubleshooting.

Independent experiment, unaffiliated with Omarchy or Blood. [MIT licensed](LICENSE).
