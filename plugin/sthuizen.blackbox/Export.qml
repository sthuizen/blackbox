import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import Quickshell
import Quickshell.Io
import qs.Commons

ColumnLayout {
    id: page
    required property var viewer
    required property var strings
    signal back()
    property int endMinute: 0
    property int minutes: 60
    property string format: "html"
    property var extras: []
    property var preview: null
    property string saved: ""
    property bool failed: false
    property int generation: 0
    readonly property bool saving: request.running && request.saving
    spacing: 10
    function t(k) { return strings.t(k) }
    function start(first,last) {
        endMinute=last
        minutes=last-first+1
        format="html"
        extras=[]
        refresh()
    }
    function reset() {
        generation++
        extras=[]
        preview=null
        saved=""
        failed=false
    }
    function toggle(key) {
        if (saving || (key==="apps" && minutes>1440)) return
        extras=extras.includes(key) ? extras.filter(x=>x!==key) : extras.concat([key])
        refresh()
    }
    function refresh() {
        generation++
        failed=false
        preview=null
        saved=""
        if (!request.running) run(false)
    }
    function run(write) {
        if (request.running || (write && !preview)) return
        request.version=generation
        request.saving=write
        request.command=[viewer.exe,"--export",format,String(minutes),"--until",String(endMinute)]
            .concat(extras.map(x=>"--"+x)).concat([write ? "--save" : "--preview"])
        request.running=true
    }
    Process {
        id: request
        property bool saving: false
        property int version: 0
        stdout: StdioCollector {
            onStreamFinished: {
                if (request.version!==page.generation) return
                try {
                    if (request.saving) {
                        let path=text.trim()
                        if (!path.startsWith("/") || !/\/blackbox\/exports\/blackbox-[0-9]+\.(csv|json|html)$/.test(path) ||
                            !path.endsWith("."+page.format) || /[\r\n]/.test(path)) throw Error()
                        page.saved=path
                    } else {
                        let d=JSON.parse(text.slice(0,4096))
                        if (!d || !Number.isInteger(d.rows) || d.rows<1 || d.rows>1440 ||
                            !Number.isInteger(d.step) || d.step!==Math.ceil(page.minutes/1440) ||
                            !Array.isArray(d.columns) || d.columns.length<6 || d.columns.length>15 ||
                            !Array.isArray(d.sample) || d.columns.length!==d.sample.length ||
                            !d.columns.every(v=>typeof v==="string" && /^[a-z_]+$/.test(v)) ||
                            !d.sample.every(v=>typeof v==="string" && v.length<=68)) throw Error()
                        page.preview=d
                    }
                } catch(e) { page.failed=true }
            }
        }
        onExited: code=>{
            if (version!==page.generation) {
                if (page.visible) Qt.callLater(()=>{ if (page.visible) page.run(false) })
            } else if (code!==0) page.failed=true
        }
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
        Action { objectName: "exportBack"; text: "‹ "+page.t("backReplay"); enabled: !page.saving; onClicked: page.back() }
        Caption { text: page.t("exportTitle"); font.bold: true; font.pixelSize: Style.font.heading }
        Item { Layout.fillWidth: true }
        Repeater {
            model: ["html","csv","json"]
            Action {
                required property string modelData
                objectName: "export"+modelData
                text: modelData.toUpperCase()
                chosen: page.format===modelData
                enabled: !page.saving
                onClicked: { page.format=modelData; page.refresh() }
            }
        }
    }
    Caption {
        Layout.fillWidth: true
        text: page.viewer.dateAt(page.endMinute-page.minutes+1)+"  –  "+page.viewer.dateAt(page.endMinute)+
            (page.preview ? "    ·    "+page.t("exportCount").arg(page.preview.rows).arg(page.preview.step) : "")
        color: page.viewer.faint
    }
    Caption { text: page.t("exportCore"); wrapMode: Text.WordWrap; Layout.fillWidth: true }
    RowLayout {
        Layout.fillHeight: true
        spacing: 16
        ColumnLayout {
            Layout.preferredWidth: 270
            Layout.maximumWidth: 270
            Layout.minimumWidth: 270
            Layout.fillHeight: true
            Caption { text: page.t("exportExtras"); font.bold: true; color: page.viewer.accent }
            Repeater {
                model: ["utc","disk","network","sensors","apps"]
                Action {
                    required property string modelData
                    objectName: "include"+modelData
                    Layout.fillWidth: true
                    chosen: page.extras.includes(modelData)
                    enabled: !page.saving && (modelData!=="apps" || page.minutes<=1440)
                    text: (chosen ? "✓  " : "+  ")+page.t("extra"+modelData)
                    onClicked: page.toggle(modelData)
                }
            }
            Caption {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                color: page.viewer.faint
                text: page.t(page.minutes>1440 ? "exportAppLimit" : "exportApps")
            }
            Item { Layout.fillHeight: true }
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredWidth: 360
            Layout.minimumWidth: 330
            radius: 8
            color: page.viewer.tile
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                Caption { text: page.t("exportSample"); font.bold: true; color: page.viewer.accent }
                ListView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 2
                    model: page.preview ? page.preview.columns : []
                    Controls.ScrollBar.vertical: Controls.ScrollBar {}
                    delegate: RowLayout {
                        required property string modelData
                        required property int index
                        width: ListView.view.width-10
                        height: 19
                        Caption { text: parent.modelData; color: page.viewer.faint }
                        Caption {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignRight
                            elide: Text.ElideMiddle
                            text: page.preview?.sample[parent.index] || "—"
                        }
                    }
                }
            }
        }
    }
    Caption {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: page.t("exportPrivacy")
        color: page.viewer.faint
    }
    RowLayout {
        Caption {
            Layout.fillWidth: true
            elide: Text.ElideMiddle
            text: page.failed ? page.t(request.saving ? "exportWriteError" : "exportReadError") :
                page.saved || (request.running ? page.t("loading") : page.t("exportLocal"))
        }
        Action {
            objectName: "exportFolder"
            visible: !!page.saved
            text: page.t("exportFolder")
            onClicked: Quickshell.execDetached(["xdg-open",page.saved.slice(0,page.saved.lastIndexOf("/"))])
        }
        Action {
            objectName: "exportSave"
            text: page.t("exportSave")
            chosen: true
            enabled: !!page.preview && !request.running && !page.saved
            onClicked: { page.failed=false; page.run(true) }
        }
    }
}
