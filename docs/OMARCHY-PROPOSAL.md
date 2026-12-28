# Draft proposal for Omarchy maintainers

## Offer Blackbox as an optional companion to crash diagnosis

Would the project be interested in a community plugin listing for [Blackbox](https://github.com/sthuizen/blackbox)? It records resource history so users can inspect what happened before a freeze, shutdown or crash. The tray shows the surrounding timeline, including CPU, RAM, disk and network peaks. GPU and battery information depend on hardware support.

Omarchy keeps responsibility for detecting and diagnosing crashes. Blackbox can correlate local readings with the event. Users choose whether to share evidence with an agent. Recording and process history require opt-in. The plugin uses user services and needs no root access to record.

I propose starting with a community listing and installation instructions. No base-image change or default background service is requested. Feedback on the handoff to the existing crash workflow would help before a stable release.
