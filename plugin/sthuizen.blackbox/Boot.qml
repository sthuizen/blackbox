import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import Quickshell.Io
import qs.Commons

ColumnLayout {
    id: page
    required property var viewer
    required property var strings
    property bool user: false
    property int mode: 0
    property var snapshot: null
    property bool failed: false
    readonly property bool history: mode===3
    readonly property var issues: snapshot ? snapshot.services.filter(r=>r.state==="failed" || r.restarts>0 || (r.result && r.result!=="success" && r.result!=="exec-condition")) : []
    readonly property var sourceRows: !snapshot ? [] : history ? snapshot.history : mode===1 ? issues :
        mode===2 ? snapshot.services : snapshot.services.filter(r=>r.startup)
    readonly property var rows: history || !filter.text.trim() ? sourceRows :
        sourceRows.filter(r=>r.name.toLowerCase().includes(filter.text.trim().toLowerCase()))
    readonly property real range: mode===0 && snapshot ? sourceRows.reduce((v,r)=>Math.max(v,r.started_us-snapshot.begin_us+(r.activation_us||0)),snapshot.userspace_us) : 0
    readonly property var metrics: {
        let s=snapshot
        if (!s) return []
        if (user) return [["bootSession",s.userspace_us]]
        let list=[["bootFirmware",s.firmware_us],["bootLoader",s.loader_us],["bootKernel",s.kernel_us]]
        if (s.initrd_us) list.push(["initrd",s.initrd_us])
        list.push(["bootSpace",s.userspace_us])
        list.unshift(["bootTotal",s.userspace_us ? list.reduce((n,p)=>n+p[1],0) : 0])
        return list
    }
    spacing: 10
    function t(k) { return strings.t(k) }
    function duration(n) {
        if (!n) return "—"
        if (n<1000) return n+" µs"
        return n<1000000 ? (n/1000).toFixed(1)+" ms" : (n/1000000).toFixed(2)+" s"
    }
    function refresh() {
        if (request.running) return
        request.command=[viewer.exe,"--boot",user ? "user" : "system"]
        request.running=true
    }
    function selectScope(value) {
        if (user===value || request.running) return
        filter.clear()
        user=value
        snapshot=null
        mode=0
        refresh()
    }
    function valid(d) {
        let n=x=>Number.isSafeInteger(x) && x>=0
        let word=x=>typeof x==="string" && /^[a-zA-Z0-9_@.\\:-]{0,255}$/.test(x)
        return d && d.user===user && typeof d.available==="boolean" && typeof d.limited==="boolean" &&
            word(d.target) && word(d.manager) &&
            [d.begin_us,d.kernel_us,d.initrd_us,d.userspace_us,d.firmware_us,d.loader_us,d.target_us].every(n) &&
            Array.isArray(d.services) && d.services.length<=1024 && d.services.every(r=>r &&
                [r.name,r.state,r.file_state,r.result].every(word) && n(r.restarts) && n(r.started_us) &&
                typeof r.startup==="boolean" && (r.activation_us===null || n(r.activation_us))) &&
            Array.isArray(d.history) && d.history.length<=12 && d.history.every(r=>r && n(r.at) && r.at<=6000000000 &&
                [r.kernel_us,r.initrd_us,r.userspace_us].every(n))
    }
    Process {
        id: request
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    let d=JSON.parse(text.slice(0,1800000))
                    if (!page.valid(d)) throw Error()
                    page.snapshot=d
                    page.failed=false
                } catch(e) { page.snapshot=null; page.failed=true }
            }
        }
        onExited: code=>{ if (code!==0) {page.snapshot=null; page.failed=true} }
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
        Action { objectName: "bootSystem"; text: page.t("bootSystem"); chosen: !page.user; enabled: !request.running; onClicked: page.selectScope(false) }
        Action { objectName: "bootUser"; text: page.t("bootUser"); chosen: page.user; enabled: !request.running; onClicked: page.selectScope(true) }
        Controls.TextField {
            id: filter
            objectName: "bootFilter"
            Layout.fillWidth: true
            Layout.preferredHeight: 33
            visible: !page.history
            maximumLength: 255
            placeholderText: page.t("bootFilter")
            color: page.viewer.ink
            placeholderTextColor: page.viewer.faint
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            background: Rectangle { color: page.viewer.tile; radius: 6; border.color: filter.activeFocus ? page.viewer.accent : "transparent" }
        }
        Caption { Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; color: page.viewer.faint
            text: page.snapshot ? page.snapshot.manager : "" }
        Action { text: page.t("refresh"); enabled: !request.running; onClicked: page.refresh() }
    }
    RowLayout {
        Repeater {
            model: page.metrics
            Rectangle {
                required property var modelData
                required property int index
                Layout.fillWidth: true
                Layout.preferredWidth: 110
                implicitHeight: 62
                radius: 6
                color: page.viewer.tile
                Column {
                    anchors.centerIn: parent
                    spacing: 4
                    Caption { anchors.horizontalCenter: parent.horizontalCenter; color: page.viewer.faint; text: modelData[0]==="initrd" ? "initrd" : page.t(modelData[0]) }
                    Caption { anchors.horizontalCenter: parent.horizontalCenter; font.bold: true; color: index===0 ? page.viewer.accent : page.viewer.ink; text: page.duration(modelData[1]) }
                }
            }
        }
        Caption { Layout.fillWidth: true; visible: page.user; text: page.snapshot ? page.snapshot.target : "" }
    }
    Caption {
        Layout.fillWidth: true
        color: page.viewer.faint
        text: page.snapshot && page.snapshot.target_us ? page.t("bootTarget").arg(page.snapshot.target).arg(page.duration(page.snapshot.target_us)) : page.t("bootIncomplete")
    }
    RowLayout {
        Repeater {
            model: ["bootStartup","bootIssues","bootAll","bootHistory"]
            Action {
                required property int index
                required property string modelData
                objectName: modelData
                visible: index!==3 || !page.user
                chosen: page.mode===index
                text: page.t(modelData)+(index===1 ? " · "+page.issues.length : "")
                onClicked: page.mode=index
            }
        }
    }
    RowLayout {
        Caption { Layout.fillWidth: true; Layout.leftMargin: 9; text: page.t(page.history ? "bootAt" : "bootService") }
        Repeater {
            model: page.history ? ["bootKernel","initrd","bootSpace","bootSum"] :
                page.mode===0 ? ["bootRange","bootActivation"] : ["bootState","bootResult","bootRestarts","bootActivation"]
            Caption {
                required property string modelData
                Layout.preferredWidth: modelData==="bootRange" ? 235 : 100
                horizontalAlignment: Text.AlignHCenter
                text: modelData==="initrd" ? modelData : page.t(modelData)
            }
        }
    }
    ListView {
        id: list
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: 4
        model: page.rows
        onModelChanged: positionViewAtBeginning()
        Controls.ScrollBar.vertical: Controls.ScrollBar {}
        delegate: Rectangle {
            id: entry
            required property var modelData
            readonly property var row: modelData
            width: ListView.view.width
            height: 38
            radius: 5
            color: page.viewer.tile
            RowLayout {
                anchors.fill: parent
                Caption {
                    Layout.leftMargin: 9
                    Layout.fillWidth: true
                    elide: Text.ElideMiddle
                    text: page.history ? Qt.locale(I18n.formatLocale).toString(new Date(entry.row.at*1000),"dd MMM yyyy  HH:mm:ss") : entry.row.name
                    HoverHandler { id: hover }
                    Controls.ToolTip.visible: hover.hovered && !page.history
                    Controls.ToolTip.text: page.history ? "" : entry.row.name+"  ·  "+page.t("bootFile")+" "+(entry.row.file_state||"—")+
                        (entry.row.startup && page.snapshot ? "  ·  "+page.t("bootOffset")+" "+page.duration(entry.row.started_us-page.snapshot.begin_us) : "")
                }
                Rectangle {
                    visible: page.mode===0
                    Layout.preferredWidth: 235
                    height: 12
                    radius: 3
                    color: page.viewer.paper
                    Rectangle {
                        visible: page.mode===0 && !!entry.row.activation_us
                        x: visible ? parent.width*Math.max(0,entry.row.started_us-page.snapshot.begin_us)/Math.max(1,page.range) : 0
                        width: visible ? Math.max(2,parent.width*entry.row.activation_us/Math.max(1,page.range)) : 0
                        height: parent.height
                        color: page.viewer.accent
                        radius: 3
                    }
                }
                Repeater {
                    model: {
                        let r=entry.row
                        if (page.history) return [r.kernel_us,r.initrd_us,r.userspace_us,r.kernel_us+r.initrd_us+r.userspace_us].map(page.duration)
                        let time=r.activation_us===0 ? "0 µs" : page.duration(r.activation_us)
                        return page.mode===0 ? [time] : [r.state||"—",r.result||"—",String(r.restarts),time]
                    }
                    Caption {
                        required property string modelData
                        Layout.preferredWidth: 100
                        horizontalAlignment: Text.AlignHCenter
                        text: modelData
                    }
                }
            }
        }
        Caption {
            visible: !list.count
            anchors.centerIn: parent
            width: parent.width-12
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: page.t(request.running ? "loading" : page.failed ? "error" : page.history ? "bootNone" :
                !page.snapshot?.available ? "bootMissing" : "bootEmpty")
        }
    }
    Caption {
        Layout.fillWidth: true
        color: page.viewer.faint
        wrapMode: Text.WordWrap
        text: page.t(page.history ? "bootRecent" : page.mode===0 ? "bootHint" : "bootNow")+
            (page.snapshot?.limited && !page.history ? " "+page.t("bootLimited") : "")
    }
}
