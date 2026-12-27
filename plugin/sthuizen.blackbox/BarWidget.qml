import QtQuick
import Quickshell.Io
import qs.Ui
import qs.Commons as Commons

BarWidget {
    id: root
    moduleName: "sthuizen.blackbox"
    implicitWidth: button.implicitWidth
    implicitHeight: button.implicitHeight
    property bool recording: false
    Commons.Translations { id: words; directory: Qt.resolvedUrl("i18n") }
    Process {
        id: status
        command: ["systemctl", "--user", "is-active", "--quiet", "blackbox.service"]
        onExited: code => root.recording = code === 0
    }
    Component.onCompleted: status.running = true
    WidgetButton {
        id: button
        anchors.fill: parent
        bar: root.bar
        text: root.recording ? "󰄙" : "󰻃"
        dimmed: !root.recording
        tooltipText: words.t(root.recording ? "runningTip" : "idleTip").replace(/[<>]/g, "")
        onTooltipHoveredChanged: if (tooltipHovered) status.running = true
        onPressed: function(code) {
            if (!root.bar) return
            if (code === Qt.RightButton)
                root.bar.run("xdg-terminal-exec -- blackbox --dashboard")
            else
                root.bar.shell.toggle(root.moduleName, "{}")
        }
    }
}
