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
