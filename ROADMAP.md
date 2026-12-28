# Blackbox roadmap

Blackbox records local Linux performance history so you can investigate slowdowns even when nothing crashes. The Blood recorder and terminal tools work independently of the desktop. On Omarchy, extend the existing crash watcher and agent with evidence from before an event. On other distributions, offer standalone diagnostics. Keep AI optional everywhere.

Weeks are planning estimates from the start of phase 9. The 30-day trial is a release gate and may extend the schedule.

| Phase | Target | Work |
| --- | --- | --- |
| 1–8 | Shipped | CLI, terminal dashboard, recorder, SQLite timeline, native viewer, Omarchy tray, reports and per-process peaks |
| 9 | Week 1 · monitoring | RSS trend checks and observer optimization shipped. Long-term assessment continues. |
| 10 | Shipped | Sustained resource detection, configurable desktop alerts and event history |
| 11 | Shipped | Historical CPU and RSS graphs and side-by-side executable comparisons from saved peak lists |
| 12A | Shipped | Structured systemd crash and OOM events, shutdown marker checks, pre-event history and optional standalone alerts |
| 12B | Shipped | Native watcher detection, manual routing and consent-based evidence handoff to Omarchy’s agent picker |
| 13 | Shipped | Live DRM processes, hardware history, thermal throttle detection and battery health on supported Linux hardware |
| 14 | Shipped | Opt-in per-process disk and established TCP rates, live and archived peaks. UDP, QUIC and short-lived flow accounting remain open. |
| 15 | Shipped | Boot stage comparison, system and user startup charts, service states, failures and restart counts |
| 16 | Shipped | High minute peaks against local 24-hour baselines, per-metric coverage and timeline inspection |
| 17 | Shipped | Pointer and selection zoom, synchronized minute replay, sustained incident markers and timeline inspection |
| 18 | Shipped | Redactable HTML, CSV and JSON exports, field previews and private local saves |
| 19 | Shipped | One-second incident and manual capture, 60 seconds of context on either side, synchronized replay and bounded retention |
| 20 | Cancelled | Cross-language collector comparison removed from scope |
| 21 | Tests shipped | Defensive review, stress and recovery tests. Live 30-day assessment pending. |
| 22 | Release candidate | v1.0.0-rc.1, automated Linux prereleases and Arch recipe. Use the [prebuilt Linux archive](docs/INSTALL.md). Stable release and new distribution work await a passing 30-day stability test. |
| 23 | After the stability test passes | Standalone Linux graphical interface |
| 24 | After Phase 23 | Optional AI troubleshooting, agent skill, local models and cloud adapters |
| 25 | After Phase 24 | Cross-distribution packaging and testing |

## Integration boundaries

Use the desktop notification daemon for resource alerts. Avoid duplicate crash and OOM notices where native services already handle them. Preserve a direct CLI recorder for systems without systemd. Prioritize Omarchy and Arch, then Ubuntu, Debian and Fedora. Expand testing to Mint, Pop!_OS, openSUSE and NixOS as packaging allows.

The proposed AI integration would support existing agents such as Codex, Claude Code and OpenCode, and offline analysis with Ollama. Show users the diagnostic payload, require explicit consent before external transmission and require approval for system changes. Monitoring must work without an account, AI or network access.

## Required stability check

**Pending.** Stable v1.0 and further distribution builds must wait until Blackbox passes the 30-day stability test. The current release candidate remains available for [no-build testing](docs/INSTALL.md).

Review the 720-hour observer report, sample coverage, service changes, restart counts, query failures and memory trends. Record the versions observed, explain any interruptions and publish the decision in the [experiment log](EXPERIMENT.md). A timer reaching 720 hours alone does not establish 30 crash-free days. A recorder crash requires a new crash-free period. If the evidence is incomplete, keep the gate open for further observation and withhold stable v1.0.

## Release targets

Measure at a documented sampling interval and workload. Aim for under 1% of one core, under 15 MiB recorder RSS, under 50 MiB for seven days of default storage, historical queries under 100 ms and 30 crash-free days. Track build cost, diagnostics, language limitations and runtime results in the [experiment log](EXPERIMENT.md). Keep personal diagnostics out of published examples.
