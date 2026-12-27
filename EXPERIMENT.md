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
