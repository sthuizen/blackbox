# Building Blackbox with Blood and Codex

Can an AI coding agent develop a useful Linux desktop tool in a young language, and can the resulting program run cheaply enough to leave on? We track both questions as the software grows. The observations below come from one implementation. There is no comparison group.

## Phase 1 · Live Linux CLI

**Environment.** Omarchy on x86-64, Blood 0.0.25, Clang 23.1.5. All runtime code uses Blood and its standard library. The CLI reads procfs and sysfs directly. No C shim, shell command or external package is needed at runtime.

### Development notes

- The agent queried local signatures with `blood map --sig` and inspected the source of `std.time.Timer.elapsed_ns` to verify the monotonic clock units. The compiler answered those questions offline.
- A first diagnostic print used `$(expression)`. It compiled and printed literally. Blood expects `${expression}`. An automated edit then introduced a syntax error. The compiler pointed to the malformed interpolation, and the smoke test now checks for literal dollar signs.
- The first complete CLI passed type checking. Lint recommended an explicit Copy declaration for the argument structure. The first eight tests passed on their first run. A ninth checks how optional counters are encoded in JSON.
- Blood's in-memory filesystem let us test disk filtering with synthetic sysfs paths. A physical disk, a partition and a mapper volume in the fixture must yield one device.
- The original Python benchmark used wait4 peak RSS. That included the launcher's memory before exec on this machine. We switched to sampling the running executable's Linux VmHWM and retained wait4 for CPU time.

### Reproduce

Run `python3 tools/measure.py` from the project root. It runs the tests twice, checks and lints, builds twice, then runs each output mode for 30 readings at the default one-second interval with output discarded. It overwrites the local blackbox executable. Preserve the compiler output to distinguish executed and cached tests.

### Baseline · 2026-12-27

The [first clean CI run](https://github.com/sthuizen/blackbox/actions/runs/52178951159) executed all nine tests on Ubuntu. No test was cached. Type checks, lint and a real CLI smoke test passed. On Omarchy, the local repeated runs each executed one test and reused eight results. Cached test totals alone would have hidden that difference.

| Local operation | Wall time |
| --- | ---: |
| Test, two consecutive runs | 832 ms / 826 ms |
| Check | 393 ms |
| Lint | 69 ms |
| Release build, unchanged source | 22 ms / 21 ms |

An earlier first release build took 1.363 s with the development cache already populated. The executable was 530,904 bytes. These are individual observations, not cold-build estimates.

| Mode | Wall | Process CPU time | One core | Sampled peak RSS |
| --- | ---: | ---: | ---: | ---: |
| Text | 30.084 s | 9.17 ms | 0.030% | 2540 KiB |
| JSON | 30.091 s | 10.51 ms | 0.035% | 2576 KiB |

The parent samples VmHWM every 100 ms, so wall time includes up to roughly one polling interval of exit detection delay. Very short peaks before the first or after the last poll can be missed. CPU time includes process launch. Terminal rendering is excluded.

Both modes were below the proposed 0.5% CPU and 50 MB memory budgets in this short test. These numbers cover four aggregate metrics only. They cannot predict the cost of recording history, tracking processes or rendering a dashboard. Repeat both modes at each milestone. For phase 2, measure the dashboard separately and check input latency under load.

## Phase 2 · Interactive terminal dashboard · 2026-12-27

Same Omarchy host, Blood 0.0.25 and Clang 23.1.5. [Implementation and clean CI run](https://github.com/sthuizen/blackbox/actions/runs/52181288904). All 14 tests executed and passed on Ubuntu, followed by lint, a release build, CLI checks and a pseudo-terminal (PTY) session.

### Resource use

| Mode | Interval | Wall | Process CPU time | One core | Sampled peak RSS |
| --- | ---: | ---: | ---: | ---: | ---: |
| Text | 1 s | 30.090 s | 9.55 ms | 0.032% | 2900 KiB |
| JSON | 1 s | 30.080 s | 10.00 ms | 0.033% | 2880 KiB |
| Dashboard | 1 s | 30.032 s | 14.70 ms | 0.049% | 3228 KiB |
| Dashboard | 100 ms | 30.042 s | 122.27 ms | 0.407% | 3260 KiB |

Text CPU changed from 0.030% to 0.032%, too small a difference to interpret from one run. Relative to the current text mode, the default dashboard added 328 KiB sampled peak RSS. Ten refreshes per second used about eight times as much CPU as one. All measurements exclude the terminal emulator and the Python reader. These 30-second runs do not establish long-term stability.

The first release build with the TUI took 6.864 s, then 40 ms unchanged. The executable grew from 530,904 to 1,092,056 bytes (2.06×). The first and repeated test passes took 1.541 s and 0.504 s. They executed two and one of the original nine tests respectively, reusing the rest. Check and lint took 15 and 14 ms. These local development timings preceded the five new dashboard tests and used a populated dependency cache.

### Responsiveness

A 90×24 PTY received the initial dashboard heading after 1.94 ms at the default interval. The first real rates require another sampling interval. In a separate run we toggled pause 40 times at a 500 ms interval, timing each space key until the changed status arrived at the PTY reader.

| Condition | Median | Maximum |
| --- | ---: | ---: |
| Normal scheduling | 0.033 ms | 0.049 ms |
| Monitor sharing one logical CPU with a busy loop | 0.036 ms | 0.233 ms |

These are short bursts with little history, measuring transport and application response. Screen painting, keyboard hardware latency and sustained input during heavy I/O remain unmeasured.

### What changed for the agent

- Blood's package manager reported the exact grants needed by tui and terminal. Six first-party packages are locked. The monitor still needs no project-specific C code.
- The compiler rejected granting the whole host in a helper. We moved the terminal providers to main and declared the helper's services. A second diagnostic identified the missing move parameter in the update callback.
- TUI ticks request a redraw. The redraw callback checks elapsed monotonic time before sampling so a keyboard burst cannot add a reading for each key. Lint flagged cloning a string inside a graph loop. Branching at the text call removed the copy.
- In-memory TUI tests check the compact screen, help and resize prompt. Separate PTY checks exercise the executable, alternate screen and terminal restoration. Manual tmux checks covered arrow keys, resizing from 86×24 to 48×12, pause, help, quit and Ctrl+C.

### Reproduce on Linux

With Python 3.11+ and Blood 0.0.25, run these commands in order on an otherwise idle machine. The contention test briefly starts a CPU-bound child on one logical CPU. No administrator access is required.

```sh
blood pkg fetch
python3 tools/measure.py
python3 tools/dashboard.py --measure
```

Phase 3 should measure an idle collector separately from its viewer, profile storage writes and test retention and recovery across restarts.

## Phase 3 · Persistent recorder · 2026-12-27

Same Omarchy host, Blood 0.0.25 and Clang 23.1.5. The recorder and dashboard run in separate processes. The recorder appends aggregate samples to a rotating pair of JSON Lines files. A viewer tracks the file identity and byte offset. No socket server or database is needed for this stage. Systemd supervises the user process.

### Measurements

| Mode | Interval | Wall | CPU time | One core | Sampled peak RSS | Log bytes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| CLI text | 1 s | 30.089 s | 9.97 ms | 0.033% | 3028 KiB | — |
| CLI JSON | 1 s | 30.063 s | 9.13 ms | 0.030% | 3028 KiB | — |
| Recorder, 30 samples | 1 s | 30.041 s | 11.38 ms | 0.038% | 3040 KiB | 5293 |
| Recorder, 300 samples | 100 ms | 30.156 s | 82.54 ms | 0.274% | 2992 KiB | 51780 |

These are individual runs on a working desktop. The CLI and recorder benchmarks overlapped briefly. No dashboard was attached during the recorder measurements. Peak RSS comes from polling VmHWM every 50 ms for the recorder. The file lengths measure logical data only. Filesystem metadata, journal writes and device-level write amplification are excluded. The default rate averaged 176 bytes per sample, roughly 14.5 MiB written per day before rotation. Both tests included a final data flush. A long-duration soak and sudden power loss are still untested.

The release binary grew from 1,092,056 to 1,206,744 bytes (+10.5%). The first timed release build after the changes took 10.947 seconds and the unchanged rebuild took 39 ms. Local tests took 1.731 and 0.666 seconds with 16 cached and 2 executed in each pass. Check and lint each took 135 ms. This was a warm development workspace.

### Blood and recovery findings

- Blood caught a potential double close. The error cleanup held a file descriptor that the success path moved into a fallible close. Isolating startup repair in its own function with a single deferred close also keeps the descriptor from retaining an old segment after rotation.
- The standard library supplied advisory locks, positional reads and writes, directory permissions and data sync. No new dependencies were needed.
- [Linux CI](https://github.com/sthuizen/blackbox/actions/runs/52185099859) runs the 18 Blood tests and process-level checks. The recorder test kills a running writer, adds a synthetic torn line, checks recovery, forces an 8 MiB rotation and checks that a duplicate writer and a symlink are refused.
- A separate local test used a temporary user service with an isolated state path. After SIGKILL, systemd reported one automatic restart and a new process ID. The same open dashboard advanced from two to four saved readings without reconnecting manually. This tests process failure, not power loss.

Run `python3 tools/measure.py` and then `python3 tools/recorder.py --measure` to repeat these checks with a temporary state directory. The next phase should compare time-range query cost, retention and recovery against this simple file baseline.

## Phases 4–7 · Archive, desktop viewer and incident reports · 2026-12-27

Blackbox 0.4.0 uses Blood 0.0.25, Clang 23.1.5 and the same Omarchy x86-64 machine. The collector, archive, CLI and reports run in Blood. The viewer is a native Qt Quick window inside Omarchy's existing Quickshell process. This lets the plugin share the shell's theme and avoids installing the separate graphics stack for Blood's desktop UI. This milestone evaluates Blood's SQL packages and its integration with a graphical client. It does not benchmark Blood's GPU renderer.

### Recording and build costs

| Mode | Wall | Process CPU | One core | Sampled peak RSS | Raw bytes |
| --- | ---: | ---: | ---: | ---: | ---: |
| Recorder, 30 readings at 1000 ms | 30.069 s | 35.13 ms | 0.117% | 8556 KiB | 5376 |
| Recorder, 300 readings at 100 ms | 30.267 s | 233.72 ms | 0.772% | 8560 KiB | 51654 |

Run `python3 tools/recorder.py --measure` to repeat the process measurements. The default recorder stayed under the original 0.5% CPU and 50 MiB targets. The fast setting exceeded the CPU goal. The default recorder used about three times the CPU and 2.8 times the resident memory of phase 3. The comparison includes sensor collection, settings checks and database work. The samples were taken with a new archive and exclude the graphical shell, long-term growth, filesystem write amplification and the cost of pruning a full archive.

Linking the additional packages grew the executable from 1,206,744 to 6,236,632 bytes. The first timed release build with SQLite took 37.805 s, an unchanged rebuild took 80 ms, and a subsequent incremental release build after changes to sensor and report code took 6.047 s. Test runs with the new SQL suite took 13.157 s (8 executed, 13 cached) and 2.508 s (3 executed, 18 cached). The [clean Ubuntu job](https://github.com/sthuizen/blackbox/actions/runs/52187915483) ran all 21 tests. Type checks, lint, the executable smoke tests and archive checks passed.

### Query latency

For a synthetic 30-day archive, a Python SQLite connection filled the Blood-created database with 43,200 consecutive minutes. CPU cycled from 0 to 100 and the other eight counters were fixed. The resulting main database file occupied 2,953,216 bytes. Median wall time over five sequential release CLI invocations includes process launch, database open, output generation and capture. No cache eviction was attempted.

| Command | Median | Result |
| --- | ---: | --- |
| `blackbox --timeline 60` | 4.05 ms | 60 minute rows |
| `blackbox --timeline 43200` | 23.03 ms | 241 aligned peak buckets including partial edges |
| `blackbox --report 43200` | 83.46 ms | 4,697 flagged minutes, first 500 detailed |

The portable archive test uses a second synthetic fixture and checks interoperability in both directions, offset queries, settings, the incident threshold, pruning and SQLite integrity. The data is synthetic. There is no month-long live stability result yet.

### Integration findings

- Blood's SQLite adapter needed explicit capabilities for both transitive packages. Aggregate queries and the upsert for same-minute peaks worked with the bundled implementation.
- This machine exposes battery current and voltage instead of power_now. Blackbox now estimates mW from those readings when direct power is unavailable. Sensor support varies between computers.
- The running shell reserves the name service for injected objects. An early callback name collided with it even though the isolated preview worked. The installed panel was retested after renaming the callback and refreshing the shell. A narrow 545×702 tile exposed clipping that wasn't visible at the default window size. The revised layout was verified at both sizes.
- The local offscreen test drives the viewer's start/stop, login, incident and settings controls with a mock systemctl and isolated state. Separately, a transient systemd user service picked up an interval change from 1000 ms to 200 ms while running. The live user recorder was left disabled.
- Reports preserve the time and threshold evidence. Aggregated peaks do not establish causes or identify a process responsible for the event.

## Phase 8 · Process monitoring and stability

Blood 0.0.25, Linux x86-64, nine locked dependencies. Process sampling, ranking, SQLite storage and queries are in Blood. The Omarchy panel reads bounded JSON. An independent Python observer can continue to check systemd even if the recorder exits.

### Short runs

Each row is one 30-second finite release capture from `python3 tools/recorder.py --measure`, on the same laptop in sequence. CPU is recorder time divided by elapsed time, as a percentage of one core. VmHWM is sampled after exec. This excludes the viewer and stability observer.

| Interval | Process history | Samples | Wall seconds | CPU | VmHWM KiB |
| --- | --- | ---: | ---: | ---: | ---: |
| 1000 ms | Off | 30 | 30.047 | 0.099% | 8472 |
| 1000 ms | On | 30 | 30.200 | 0.574% | 8392 |
| 100 ms | Off | 300 | 30.293 | 0.799% | 8452 |
| 100 ms | On | 300 | 30.442 | 1.242% | 8416 |

At one second, scanning added 0.475 percentage points of one core. Work scales with the visible process table. The small memory differences do not demonstrate savings. The recorder sleeps between samples, so scan time adds to elapsed time. Plain live text and JSON without recording used 0.038% and 0.040% of one core over 30 samples.

A release build after adding the collector took 25.389 s with existing caches. After a timestamp edit an incremental build took 3.767 s and a repeat took 0.080 s. The executable measured 6,277,592 bytes. The 25 Blood tests passed, with 22 cached on the final incremental run. An intermediate slice of the stat line needed an owned copy before splitting. Lint caught an unused clock capability after timestamp capture moved to the recorder.

A Python SQLite fixture populated 10,080 consecutive synthetic minutes with two five-row snapshots per minute. The database occupied 8,290,304 bytes. Ten consecutive release CLI queries for a 180-minute range took a median 5.14 ms including process startup and output capture. Row size depends on executable names and JSON formatting. This fixture tests query scale only.

### Validation and follow-up

Tests cover hostile stat names, UID filtering, PID reuse, a CPU-bound child, independent peak selection, retention, off-by-default behavior, and the viewer switch and historical RAM list. The installed shell needed a refresh to expose the fourth tab. Both the live recorder and independent user timer were started. The observer's first scheduled check returned RSS, CPU and a successful timeline query. Synthetic time advances verified milestone generation and restart accounting. Real 24-hour, 72-hour and seven-day results are pending. Compare CPU, RSS, archive growth, service changes and gaps with observer coverage before drawing conclusions. Only publish aggregate measurements.

## Phase 9 · Stability analysis

Blood 0.0.25. Over the first 13 checks spanning about 51 minutes the recorder grew by 152 KiB RSS with median CPU at 0.557% of one core. No automatic restarts or query failures were observed. This is insufficient coverage for a leak assessment. The observer now evaluates roughly six uninterrupted hours of RSS medians. Synthetic tests cover growth, steady usage, a restart and a gap. Intentional upgrades break the trend window but preserve collected checks and milestone timing.

An experimental byte scan of the three needed stat fields avoided splitting every field. In consecutive 30-sample, one-second release recordings with process history enabled, the original used 0.443% of one core and the candidate used 0.456%. This single pair shows no clear benefit, so we retained the simpler parser and an extra truncation test. The independent observer now reads only the latest and oldest records on regular writes instead of decoding the entire history twice. Full decoding is reserved for reports and milestones.

## Phase 10 · Sustained resource incidents

Blood 0.0.25 with the same nine dependencies. The detector shares sensor reads with the archive and uses independent streaks per metric. Minute maxima alone would turn transient spikes into sustained alerts. Blood required the Process capability at the program entry point and an explicit optional result to handle both execution and nonzero-exit errors. Lint favored copying the small streak value and keeping the larger detector move-only.

The initial incremental release build took 15.837 s. A follow-up took 4.709 s. The resulting binary measured 6,367,704 bytes. The final Blood run passed 29 tests, including 23 cached. The offscreen viewer test saved an alert policy using temporary state. A simulated unresponsive notification helper timed out in 1.002 s. An isolated fixture confirmed the 2,048-row retention cap and 200-row output cap. A real test request succeeded from a transient user service.

| Sampling interval | Process history | CPU, one core | Peak RSS (KiB) |
| --- | --- | ---: | ---: |
| 1000 ms | Off | 0.117% | 8,528 |
| 1000 ms | On | 0.590% | 8,548 |
| 100 ms | Off | 0.763% | 8,540 |
| 100 ms | On | 1.250% | 8,468 |

One 30-second run per setting using `python3 tools/recorder.py --measure`, with local detection enabled and desktop delivery disabled. The benchmark started during development before a follow-up change to the incident reader and copy annotations. Other development work ran concurrently. Compare directionally with phase 8. The default one-second recorder with process history stayed under the 1% target in this test. The 100 ms configuration exceeded it. No long-term conclusion yet. The deployment restart produced one expected service change and preserved the observation history.

## Phase 11 · Historical process explorer

Blood 0.0.25, nine locked dependencies. The new read-only command uses the existing process snapshots. The writer, collection policy and schema are unchanged. A comparison groups by executable basename and retains independent single-process maxima. Counting distinct minutes prevents overlapping peak lists and multiple PIDs from inflating coverage. Missing observations remain gaps.

The compiler caught a borrowed map key view surviving into a removal loop. Converting it to an owned vector with `to_vec()` allowed moving the series out of the map. The first incremental release build took 13.120 s and a subsequent build after a help text edit took 2.241 s. The binary grew from 6,367,704 to 6,400,472 bytes. All 31 Blood tests passed, including 28 cached in the final run.

Run `python3 tools/explorer.py --measure` for a synthetic seven-day database with 20,160 frames of five entries each, repeating the same five executable names. Ten consecutive release invocations per window, median elapsed time including startup, output capture and Python JSON decoding. No cache eviction. High executable churn may cost more.

| Requested window | Median |
| --- | ---: |
| 1 hour | 5.25 ms |
| 6 hours | 6.56 ms |
| 24 hours | 10.10 ms |
| 7 days | 34.20 ms |

Portable tests exercise bounds, malformed data, repeated names, absent windows and priority selection. The offscreen Omarchy test opens a snapshot row, selects a second executable, changes the time range and returns to the peak list. Previewing synthetic data caught a collision with Qt's reserved layout properties. The final chart was checked at 920×670 and 545×702. The independent stability trial continues across the reader upgrade.

## Phases 12A and 12B · Crash investigation and Omarchy handoff

Blood 0.0.25, nine locked dependencies. The initial incremental release build took 9.447 s. Adding optional PID history and distinguishing crash time from journal delivery took 5.812 s to rebuild. The binary grew from 6,400,472 to 6,445,528 bytes. All 33 Blood tests passed with 28 cached. The recorder did not require a restart.

The local system's shutdown marker came from logind. An initial PID 1 filter missed it. The final query checks the root-owned shutdown message ID. An absent marker is inconclusive. Standalone polling uses journal delivery time because a core dump can arrive after its event time. Evidence uses the event timestamp and excludes that minute. The real crash available during testing had no preceding Blackbox coverage. Synthetic tests checked complete and partial coverage, foreign users, malformed fields, delayed delivery, duplicate suppression and the privacy boundary. The offscreen viewer exercised the agent handoff against a mock executable. No live agent was contacted.

Ten sequential release CLI calls per query with warm caches, measured by `python3 tools/crashes.py --measure`. Timing includes process launch, system tools, local reads and Python JSON parsing.

| Operation | Median |
| --- | ---: |
| Detect integration mode | 4.40 ms |
| Query 24 hours of journal events and check previous boot | 14.71 ms |
| Query five preceding minutes and count journal warnings | 6.60 ms |

Journal volume, permissions and storage affect latency. These are on-demand costs. Blackbox's standalone timer stayed disabled on the Omarchy test machine. The ongoing observer reported 47 checks across 3.59 hours, no failed timeline queries and no automatic restarts. Continuous RSS coverage since the earlier upgrade remained below six hours.

## Phase 13 · Hardware monitoring

Blood 0.0.25 and nine locked dependencies. Incremental release builds took 8.939 s for the first collector, 9.727 s after adding GPU process accounting and 6.755 s after adding AMD thermal flags. The release binary grew from 6,445,528 to 6,552,024 bytes. All 38 Blood tests passed, including 32 cached on the final run. Check and lint passed.

Ten consecutive release invocations per operation from `python3 tools/hardware.py --measure`. Median elapsed time includes process launch and JSON decoding where applicable. CPU time covers child user and system time, excluding the caller, systemd and UI. Tests used temporary state and a short archive.

| Query | Wall time | CPU time |
| --- | ---: | ---: |
| Hardware overview | 1.76 ms | 1.63 ms |
| Hardware sample and SQLite write | 2.68 ms | 2.49 ms |
| Hardware history | 1.95 ms | 1.78 ms |
| Per-process GPU activity | 320.33 ms | 19.83 ms |

A 300 ms separation between DRM observations dominates the process query. This scan runs only on request, including while the GPU process view is open. The independent 30-second sampler stores aggregate values and keeps the main recorder session intact. Its timer checks the main service before sampling.

The initial GPU driver lookup rejected a relative sysfs link. Extracting the sanitized basename fixed it. The test laptop lacked standard CPU thermal counters. Checking MP1 and the GPU metrics table version allowed a narrower AMD reader. Tests distinguish thermal bits from power and PROCHOT flags. Simulated counter increases, resets, boot changes, stale samples and repeated minute writes passed. No forced overheating was used. Live VRAM, thermal flags, charge, cycle count and capacity readings matched direct kernel reads.

The running recorder's invocation was unchanged. Over 5.34 hours of the existing observation series there were 68 checks, zero automatic restarts and zero failed timeline queries. The continuous memory trend still had only 4.38 hours on the current invocation. Hardware archive size tracking was added without dropping previous observations. Longer-term results remain pending.

## Phase 14 · Process disk and TCP activity

Blood 0.0.25 with nine locked packages. No additional Blood dependency was needed. The first incremental release build took 12.905 seconds. The executable grew from 6,552,024 to 6,629,848 bytes (+77,824). Check and lint passed. All 41 tests passed on the final run, including 37 cached results.

Local release measurements with warm caches from `python3 tools/io_activity.py --measure` include process startup and child CPU time. Scan cost depends on the number of visible processes, descriptors and sockets.

| Operation | Runs | Median wall time | Median CPU time |
| --- | ---: | ---: | ---: |
| Live pair of scans including a one-second wait | 5 | 1,056.68 ms | 56.2 ms |
| One-hour query against a small archive | 10 | 1.80 ms | 1.63 ms |
| Three ten-second intervals including the initial scan | 1 | 30,129.02 ms | 117.8 ms |

The short background run used about 0.39% of one CPU core. The first systemd observation interval measured 0.28%. Neither measures sustained cost on a busy server. A separate service keeps the main recorder cadence independent of descriptor walks and the external ss command. The stability observer now measures that service independently.

Blood rejected a try expression for integer parsing with multiple failure variants. Explicit fallback values let the parser reject malformed counters without propagating either error. Typed maps made it straightforward to match PID start times, socket inodes, cookies and owners. The remaining uncertainty comes from independent Linux snapshots. A socket that opens and closes between scans disappears entirely. Results cover established TCP only. Addresses and ports in temporary ss output are discarded.

A controlled storage write and bidirectional loopback transfer identified the test process. Integration checks covered missing ss, privacy defaults, history expiry and SQLite integrity. The viewer passed offscreen navigation and real live and historical reads. The main recorder kept the same invocation during deployment. At 5.59 hours the observer had recorded 72 checks, one earlier invocation change, zero automatic restarts and zero failed timeline queries. The current uninterrupted series was 4.63 hours, still short of the six-hour memory trend threshold.

## Phase 15 · Boot, startup and systemd services

Blood 0.0.25, nine locked packages, no new dependencies. The initial incremental release build took 8.386 seconds. A subsequent incremental build after adding the manager start timestamp took 6.382 seconds. The executable grew from 6,629,848 to 6,666,712 bytes (+36,864). All 44 Blood tests passed, including 37 cached results. Check and lint passed.

Ten warm runs per scope with `python3 tools/boot.py --measure` produced these medians. Wall time includes CLI startup, helper commands and Python JSON decoding. CPU measures the child processes and excludes work in the systemd manager.

| On-demand snapshot | Services | Wall time | CPU time |
| --- | ---: | ---: | ---: |
| System plus recent journal records | 135 | 177.29 ms | 60.68 ms |
| User manager | 47 | 88.74 ms | 26.75 ms |

The larger snapshot exceeded 100 ms. It queries the live manager and journal, separate from the historical SQLite benchmarks. The viewer reads it on demand to avoid periodic service queries. No new recorder task, timer or archive was needed.

The first attempt combined two fallible JSON lookups with fallback expressions in one condition. The compiler reported an unhandled failure. Splitting the fields into local bindings fixed it. Ownership checks caught reuse of the scope string across command argument vectors. Explicit clones resolved that diagnostic. The linter also identified a small value-only record suitable for Copy.

On the test machine, some of the slowest service activations happened after manager startup. Separating those by monotonic start time avoided misclassifying later work. Three inactive user units had skipped execution conditions. The initial filter treated these as failures. The corrected view keeps them in the full list and a fixture covers that case. Current timings agreed with systemd-analyze. Synthetic tests include reversed timestamps, missing managers, unavailable history, PID validation and filtering. Earlier boots supply stage totals only. A later activation can replace the startup timing for a service.

Deployment preserved the main recorder invocation. Across 76 observations over 5.92 hours, the series showed one earlier invocation change, zero automatic restarts and zero failed timeline queries. The latest uninterrupted series was 4.96 hours. Long-term memory and stability assessments remain open.

## Phase 16 · Local historical baselines

Blood 0.0.25 with nine locked packages. The first incremental release build took 10.843 seconds. The executable grew from 6,666,712 to 6,719,960 bytes (+53,248). Check and lint passed. All 47 Blood tests passed, with 43 cached on the final run.

Ten warm release runs per window using `python3 tools/anomalies.py --measure` and a synthetic SQLite archive gave the following medians. Wall time includes CLI launch, query, detection, serialization and Python decoding. CPU measures child time.

| Review window | Earlier minutes | Wall time | CPU time |
| --- | ---: | ---: | ---: |
| 60 minutes | 1,440 | 4.01 ms | 3.80 ms |
| 1,440 minutes | 1,440 | 6.47 ms | 6.04 ms |

The detector reuses the minute archive and runs on request. It adds no work to the background sampler. The first check found two private names already defined in other Blood files. Naming the record MetricBaseline and the function detect_anomalies resolved the namespace collisions. Integer medians, absolute deviations and nearest-rank percentiles kept the calculation deterministic. The minimum rises and six-MAD rule have yet to be calibrated across machines.

Tests covered a flat baseline, invalid values, missing sensors, the 60-observation boundary, gaps, isolated windows, event grouping and truncation. An independent local SQLite and Python calculation agreed with the Blood thresholds and event counts across all four viewer windows. The full-day window had no earlier observations on the test machine. The viewer now distinguishes unavailable comparisons from quiet windows. Selecting a real event held its metric and peak minute on Timeline. Only synthetic examples are published.

The existing observer recorded 97 checks over 7.68 hours, one earlier invocation change, zero automatic restarts and zero failed timeline queries. The latest six-hour RSS window had successive two-hour medians of 8,904, 8,908 and 9,308 KiB. The 404 KiB rise was below the investigation threshold. The recorder invocation remained unchanged through this installation. Monitoring continues for the longer milestones.

## Phase 17 · Timeline zoom and incident replay

Blood 0.0.25, nine locked packages. The incremental release build took 6.218 seconds. The executable grew from 6,719,960 to 6,728,152 bytes (+8,192). Check and lint passed. All 49 Blood tests passed, including 45 cached results on the final run.

Twenty warm invocations per size with `python3 tools/replay.py --measure` used a temporary SQLite archive with a recording gap and incident markers. Wall time includes CLI startup, archive reads, serialization and Python decoding. CPU measures the child process. These measurements exclude QML rendering.

| Replay size | Median wall time | Median CPU time |
| --- | ---: | ---: |
| 21 minutes | 2.19 ms | 2.04 ms |
| 241 minutes | 2.58 ms | 2.13 ms |

The compiler rejected a contains method on a fixed string array. A short explicit loop validates the metric instead. Blood's optional peak records serialize gaps as null, keeping a real zero distinct from a missing minute. A single bounded load supplies playback. The nine plots share a cursor, so playback does not spawn a command per frame.

Synthetic tests exercised latest-peak ties, independent metric selection, clipping at the current minute, gaps, marker boundaries and an archive without an incident table. QtTest simulated wheel zoom, drag selection and click-to-hold. The viewer test also checked replay from the report and alerts, playback speed, stepping, changing context and returning to Timeline. A missing bucket previously fell back to the latest reading on hover. A separate empty selection now prevents that. On the installed viewer a six-hour chart selection resolved to a matching CPU peak and returned to its precise minute after playback.

The main recorder invocation stayed unchanged. At 8.26 hours, 104 observations showed no automatic restarts or failed timeline queries. The rolling RSS change of 404 KiB remained below the investigation threshold. Longer monitoring continues. Replay uses minute peaks and cannot recover the ordering of individual samples within a minute.

## Phase 18 · Redactable diagnostics

Blood 0.0.25, nine locked packages. The first incremental release build took 12.955 seconds. The final small range validation edit rebuilt in 2.515 seconds. The binary grew from 6,728,152 to 6,769,112 bytes (+40,960). Check and lint passed. All 51 Blood tests passed, including 47 cached on the final run.

Ten warm runs per case with `python3 tools/exports.py --measure` used a synthetic 30-day archive. Medians include CLI launch, SQL grouping, formatting, pipe transfer and Python text decoding. CPU measures child time. The benchmark uses default columns and excludes file sync and viewer rendering.

| Format | 60 minutes wall / CPU | 30 days wall / CPU |
| --- | ---: | ---: |
| HTML | 3.86 / 3.68 ms | 26.62 / 26.05 ms |
| CSV | 3.89 / 3.55 ms | 25.53 / 25.09 ms |
| JSON | 3.91 / 3.69 ms | 26.30 / 25.80 ms |

One allowlist projects the archive into columns and cells before rendering. The formats share missing-value semantics. Blood's JSON encoder handles strings, and exclusive file creation with explicit mode 0600 avoids overwriting a previous report. Default reports do not query the separate process database. The optional names are limited to one CPU leader and one RAM leader per recorded minute. Bucketing longer windows keeps the output bounded but loses the ordering of individual peaks.

Testing compared parsed HTML, CSV and JSON across default, individual and combined options. Synthetic cases included markup, formula-like names, missing metrics, private incident text, symbolic links and repeated saves. The original end-time check could invalidate a pinned 30-day range at a minute boundary. The absolute end is now validated separately from window length. The first Qt layout pushed the preview offscreen. Explicit width constraints fixed it in both regular and tiled windows. The installed viewer cleared optional fields on leaving. Local CLI checks found matching row counts across formats. The published report and screenshot use synthetic data.

At 8.43 hours the observer had logged 106 checks, no automatic restarts and no failed queries. The rolling RSS change remained below the investigation threshold. The main recorder invocation did not change during deployment. Export queries run only on request.

## Phase 19 · One-second incident captures

Blood 0.0.25 with nine locked packages. The first incremental release build took 9.810 seconds. A subsequent build took 9.071 seconds. The binary grew from 6,769,112 to 6,793,688 bytes (+24,576). Check and lint passed. All 53 Blood tests passed, with 49 cached on the final run.

The main recorder already rotates raw CPU, memory, disk and network readings. Those files can roll over and lack GPU, temperature and battery observations. An independent Blood worker uses the existing sampling functions for all nine metrics, including when the main interval is longer. This preserves the main invocation and makes the extra cost measurable. The tradeoff is that the two sample clocks are independent.

| Operation | Median wall time | Median CPU time |
| --- | ---: | ---: |
| List one capture | 2.23 ms | 1.83 ms |
| Load a 121-second capture | 3.28 ms | 2.39 ms |

These are 20 warm CLI runs per operation, including process launch and Python JSON decoding. CPU time measures the child. The first two systemd observation intervals measured 0.1293% and 0.1027% of one core for the capture service. Its latest RSS was 9,076 KiB, which includes shared pages. The archive was 12,288 bytes after one complete manual window. These early readings do not measure a sustained incident storm.

Blood lint identified an 80-byte record marked Copy. Removing the derive kept the row borrowed. The first prototype used a single request file that could lose consecutive manual triggers. A timestamp key in SQLite now retains distinct seconds. The original replay entry point rejected seconds as out-of-range minutes. A regression test now opens the second-scale view, checks a gap and inspects the correct timeline minute.

A live manual trigger retained 121 distinct seconds covering both boundaries. The installed viewer replayed the window at 4× and held its focus minute. A temporary low-threshold recorder generated sustained RAM activity with desktop alerts off. Integration tests checked overlap, single-writer protection, restart, retention, private permissions and SQLite integrity. Published screenshots use synthetic data.

At 10.59 hours, 134 observations showed zero automatic recorder restarts and zero failed timeline queries. All three two-hour RSS medians were 9,308 KiB. Deployment left the recorder invocation unchanged. Longer-term tracking continues.

## Phase 21 · Private state, stress and recovery

Phase 20 was cancelled. This run measures Blackbox in Blood 0.0.25 on one Linux host. The 0.16.0 incremental release build took 9.775 seconds and produced 6,789,592 bytes, 4,096 fewer than 0.15.0. All 53 Blood tests passed (49 cached). Check and lint passed. Blood supplied nonblocking no-follow reads, descriptor metadata and bounded positional reads. SQLite still needs a pathname, so the database checks cannot guarantee an atomic open. The Python harness handles Linux signals, resource limits and concurrent CLI launches outside the monitor.

The defensive review covered private state, process consent, export defaults, the viewer confirmation before sharing crash evidence and systemd user units. All six services set a private umask and disable privilege gains. Unit verification and offscreen viewer tests passed locally. This review does not establish isolation from other software running under the same account.

### Concurrent history queries

With 43,200 synthetic minutes, eight readers ran for 30 seconds alongside a 100 ms recorder. All 300 expected new raw samples and 5,016 queries completed. The archive passed SQLite integrity checking. Times include process launch and output collection. Each client paused 35 ms between requests. These are short local measurements, not latency guarantees.

| Command | Calls | Median ms | p95 ms |
| --- | ---: | ---: | ---: |
| Timeline | 1,254 | 5.63 | 7.10 |
| Replay | 1,254 | 7.20 | 8.42 |
| Anomalies | 1,254 | 8.92 | 9.91 |
| JSON export | 1,254 | 26.63 | 28.39 |

### Failure and recovery

Three local runs of `python3 tools/recovery.py` passed in temporary state. Each killed a disposable recorder five times, tested lock exclusion, appended an incomplete final line and checked recovery on the next launch. A damaged archive stayed intact while raw logging continued. A manual restore recovered timeline access. A child-only file size limit tested failed writes and partial export cleanup without filling the host disk. Keeping a SQLite reader open ensured the write limit reached the export. Physical power loss and actual filesystem exhaustion remain untested.

CI runs the recovery checks and a five-second stress test. Run `python3 tools/stress.py --extended` to repeat the longer workload.

### Stability follow-up

At 11.01 elapsed hours the existing series had 140 observations, one invocation change, zero systemd restarts and zero failed timeline queries. Three two-hour RSS medians were all 9,308 KiB. These observations span earlier builds. The live recorder stayed running during the tests. The previous 2,304-check limit covered only eight days at five-minute intervals. The new 10,000-check limit covers the planned 720-hour checkpoint. Simulated timestamps tested milestone generation and pruning. The real 30-day assessment remains open and requires reviewing gaps and invocation changes.

## Phase 22 · Preparing 1.0.0-rc.1

Blood 0.0.25 accepted the prerelease version. The incremental release build after updating the version took 3.628 seconds. Two warm rebuilds took 82 and 81 ms. The local executable remained 6,789,592 bytes. Both timed test runs passed 53 tests including 49 cached, taking 7.805 and 2.445 seconds. Check and lint took 39 and 38 ms.

On this machine, `python3 tools/measure.py` sampled the CLI once per second for 30 readings per mode. Text used 0.031% of one core with a sampled 4,320 KiB peak. JSON used 0.040% and 4,236 KiB. These short CLI runs exclude persistent recording and the tray. The existing observer continued independently, with 148 checks in 11.68 hours, one invocation change, zero automatic restarts and zero failed queries. No RC uptime is claimed.

The first measurement attempt after Arch packaging failed because Blood rejects the symlinks created by makepkg even in a Git-ignored subdirectory. Moving packaging work outside the checkout restored the normal build. Arch vercmp places 1.0.0rc1 above 0.16.0 and below 1.0.0. A staged package retained settings from 0.16.0, appended two samples to two existing samples and left the timeline readable by both versions. The Omarchy plugin validator and offscreen viewer checks passed.

Tagged candidates use the same verification steps as branch builds. The workflow checks that the CLI, Blood package, plugin and tag agree, tests a repeated installation in a temporary home, and publishes a prerelease with an unsigned checksum manifest. The stable gate still requires real long-term observations and review of resource budgets.

### Published candidate verification

The [tag workflow](https://github.com/sthuizen/blackbox/actions/runs/52381779609) published the [Linux x86-64 prerelease](https://github.com/sthuizen/blackbox/releases/tag/v1.0.0-rc.1). The Ubuntu CI binary was 6,759,752 bytes, compared with 6,789,592 on the local Arch toolchain. The release archive was 4,140,744 bytes. Use the published checksum for that archive. Local and hosted builds are not byte-identical.

On Arch, makepkg fetched the released archive using the published recipe. Both checksums matched. We extracted the resulting package without changing the host package database. The packaged CLI passed the smoke suite, five forced restarts and a five-second concurrent run with 50 samples, 320 completed queries and a successful SQLite integrity check. The packaged plugin passed validation. The 0.16.0 settings and two-way timeline checks passed again with the downloaded build. This covers staging and reading shared history, not a full pacman transaction or long-term RC operation.

## RC2 fan history

Blood 0.0.25 on Linux x86-64. All 54 Blood tests, check, lint, release build, compiled CLI smoke, hardware integration, plugin checks and offscreen Qt controls passed. Warm local medians over ten invocations of tools/hardware.py --measure, before and after, in wall / CPU milliseconds.

| Command | Before | After |
| --- | --- | --- |
| --hardware | 1.94 / 1.80 | 2.34 / 2.10 |
| --hardware-sample | 2.94 / 2.66 | 3.67 / 3.31 |
| --hardware-history | 1.68 / 1.50 | 1.95 / 1.75 |

The one-second recorder is unchanged. Cooling state cannot supply RPM, so the optional 30-second sampler reads hwmon tachometers. A companion table preserves the old nine-column inserts on rollback. The fastest fan may change identity on multi-fan systems. Independent bucket peaks cannot resolve sub-minute lag. No failed build or test attempts in this milestone.

Both GitHub workflows passed for c4cb8cb. Verified the downloaded RC2 archive and PKGBUILD against SHA256SUMS, checked the published executable on live hardware and ran makepkg --verifysource. The offscreen Qt test also checks the fan scale, hover selection and missing versus stopped display. The top-level proxy lacked a QML engine for screenshot capture, so the synthetic preview uses the viewer's inner scene.
