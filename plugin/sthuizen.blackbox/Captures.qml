import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import Quickshell.Io
import qs.Commons

ColumnLayout {
    id: page
    required property var viewer
    required property var strings
    signal back()
    signal inspect(real stamp)
    property var marks: []
    property bool failed: false
    property bool stopped: false
    property real now: Date.now()/1000
    spacing: 10
    function t(k) { return strings.t(k) }
    function refresh() {
        now=Date.now()/1000
        if (!query.running) query.running=true
    }
    Process {
        id: query
        command: [page.viewer.exe,"--captures"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    let d=JSON.parse(text.slice(0,16000))
                    if (!Array.isArray(d) || d.length>128 || !d.every(r=>r && Number.isSafeInteger(r.stamp) &&
                        r.stamp>0 && r.stamp<6000000000 && [0,1].includes(r.manual))) throw Error()
                    if (JSON.stringify(d)!==JSON.stringify(page.marks)) page.marks=d
                    page.failed=false
                } catch(e) { page.failed=true; page.marks=[] }
            }
        }
        onExited: code=>{ if (code!==0) {page.failed=true; page.marks=[]} }
    }
    Process {
        id: manual
        command: [page.viewer.exe,"--capture-now"]
        onExited: code=>{ page.stopped=code!==0; page.refresh() }
    }
    component Caption: Text {
        textFormat: Text.PlainText
        color: page.viewer.ink
        font.family: Style.font.family
        font.pixelSize: Style.font.subtitle
        elide: Text.ElideRight
    }
    component Action: Controls.AbstractButton {
        id: action
        property bool chosen: false
        implicitHeight: 33
        implicitWidth: label.implicitWidth+20
        opacity: enabled ? 1 : 0.4
        hoverEnabled: true
        background: Rectangle {
            radius: 6
            color: action.hovered || action.chosen ? Qt.tint(page.viewer.paper,Qt.alpha(page.viewer.accent,0.22)) : page.viewer.tile
            border.color: page.viewer.accent
            border.width: action.chosen || action.visualFocus ? 1 : 0
        }
        contentItem: Caption { id: label; text: action.text; verticalAlignment: Text.AlignVCenter; horizontalAlignment: Text.AlignHCenter }
    }
    RowLayout {
        Action { objectName: "capturesBack"; text: "‹ "+page.t("incidents"); onClicked: page.back() }
        Caption { text: page.t("captureTitle"); font.bold: true; font.pixelSize: Style.font.heading }
        Item { Layout.fillWidth: true }
        Action { text: page.t("refresh"); enabled: !query.running; onClicked: page.refresh() }
        Action { objectName: "manualCapture"; text: page.t("manualCapture"); chosen: true; enabled: !manual.running && !query.running; onClicked: manual.running=true }
    }
    Caption {
        text: page.t(page.stopped ? "captureStopped" : "captureHelp")
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        color: page.viewer.faint
    }
    ListView {
        id: list
        Layout.fillWidth: true
        Layout.fillHeight: true
        model: page.marks
        clip: true
        spacing: 5
        Controls.ScrollBar.vertical: Controls.ScrollBar {}
        delegate: Controls.AbstractButton {
            id: row
            required property var modelData
            required property int index
            objectName: "captureRow"+index
            width: ListView.view.width
            height: 45
            hoverEnabled: true
            onClicked: page.inspect(modelData.stamp)
            background: Rectangle {
                radius: 6
                color: row.hovered || row.visualFocus ? Qt.tint(page.viewer.tile,Qt.alpha(page.viewer.accent,0.18)) : page.viewer.tile
            }
            contentItem: RowLayout {
                Caption {
                    Layout.leftMargin: 12
                    Layout.preferredWidth: 210
                    font.bold: true
                    text: Qt.locale(I18n.formatLocale).toString(new Date(row.modelData.stamp*1000),"dd MMM yyyy  HH:mm:ss")
                }
                Caption { Layout.fillWidth: true; text: page.t(row.modelData.manual ? "manualMark" : "incidentMarker") }
                Caption { text: page.now<row.modelData.stamp+63 ? page.t("stillCapturing") : ""; color: page.viewer.faint }
                Caption { Layout.rightMargin: 12; text: page.t("replay")+" ›"; color: page.viewer.accent }
            }
        }
    }
    Caption { visible: !list.count; Layout.fillWidth: true; text: page.t(page.failed ? "captureError" : "captureEmpty"); wrapMode: Text.WordWrap }
    Caption { Layout.fillWidth: true; text: page.t("captureRetention"); wrapMode: Text.WordWrap; color: page.viewer.faint }
}
