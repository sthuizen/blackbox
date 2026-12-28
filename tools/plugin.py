"""Portable plugin packaging and plain-text regression checks."""
from pathlib import Path
import json
import re

folder = Path("plugin/sthuizen.blackbox")
manifest = json.loads((folder / "manifest.json").read_text())
assert manifest["id"] == folder.name
for filename in manifest["entryPoints"].values():
    assert (folder / filename).is_file()
widget = (folder / "BarWidget.qml").read_text()
viewer = (folder / "Viewer.qml").read_text() + (folder / "Explorer.qml").read_text() + (folder / "Crashes.qml").read_text() + (folder / "Hardware.qml").read_text() + (folder / "Activity.qml").read_text() + (folder / "Boot.qml").read_text() + (folder / "Anomalies.qml").read_text() + (folder / "Replay.qml").read_text() + (folder / "Export.qml").read_text() + (folder / "Captures.qml").read_text()
strings = json.loads((folder / "i18n/en.json").read_text())
assert all("<" not in s and ">" not in s for s in strings.values())
assert set(re.findall(r'tr\.t\("([a-zA-Z]+)"', viewer)) <= strings.keys()
assert "textFormat: Text.PlainText" in viewer
assert "textFormat: TextEdit.PlainText" in viewer
tips = [line for line in widget.splitlines() if "tooltipText:" in line]
assert len(tips) == 1 and '.replace(/[<>]/g, "")' in tips[0]
assert "shell: true" not in viewer
print("Plugin manifest, strings and text checks passed")
