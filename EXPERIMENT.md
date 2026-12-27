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
