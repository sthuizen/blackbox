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
    property bool tcp: false
    property int span: 0
    property int offset: 0
    property var dataSet: null
    property bool failed: false
    property int sort: 0
    readonly property var frame: dataSet ? (tcp ? dataSet.tcp : dataSet.disk) : null
    readonly property var rows: {
        if (!frame) return []
        if (!sort) return frame.rows
        let field = sort === 1 ? "input_bps" : "output_bps"
        return frame.rows.slice().sort((a,b)=>b[field]-a[field] || a.pid-b.pid)
    }
    spacing: 10
    function t(k) { return strings.t(k) }
    function start() {
        tcp = ["rx","tx"].includes(viewer.field)
        if (viewer.held && viewer.point) {
            let age = Math.floor(Date.now()/60000)-viewer.lastMinute
            let width = viewer.lastMinute-viewer.firstMinute+1
            if (age >= 0 && age+width <= 10080) { jump(width,age); return }
        }
        jump(0,0)
    }
    function jump(minutes,back) {
        span = minutes
        offset = Math.max(0,Math.min(10080-span,back))
        dataSet = null
        sort = 0
        refresh()
    }
    function refresh() {
        if (request.running) { request.pending = true; return }
        request.command = span ? [viewer.exe,"--io-history",String(span),String(offset)] : [viewer.exe,"--io","1000"]
        request.running = true
    }
    function valid(f) {
        let num = n => Number.isSafeInteger(n) && n >= 0
        return f === null || (f && num(f.stamp) && f.stamp<6000000000000 && num(f.elapsed_ms) &&
            num(f.observed) && num(f.total_bps) && typeof f.limited==="boolean" &&
            Array.isArray(f.rows) && f.rows.length <= (span ? 5 : 20) && f.rows.every(r=>r &&
            num(r.pid) && r.pid>0 && typeof r.name==="string" && /^[A-Za-z0-9._+-]{1,64}$/.test(r.name) &&
            num(r.input_bps) && num(r.output_bps)))
    }
    function emptyMessage() {
        if (failed) return t("historyError")
        if (!dataSet) return t("loading")
        if (!span && !dataSet.enabled) return t("taskOff")
        if (!frame) return t(span ? "noIoHistory" : tcp ? "noSs" : "noDisk")
        return t(frame.observed ? "ioIdle" : "noSockets")
    }
    Process {
        id: request
        property bool pending: false
        stdout: StdioCollector {
            onStreamFinished: {
                if (request.pending) return
                try {
                    let d = JSON.parse(text.slice(0,18000))
                    if (!page.valid(d.disk) || !page.valid(d.tcp)) throw Error()
                    if (page.span ? (!Number.isSafeInteger(d.first) || !Number.isSafeInteger(d.last) ||
                        d.first<1 || d.last>=100000000 || d.last-d.first+1!==page.span) : typeof d.enabled!=="boolean") throw Error()
                    page.dataSet = d
                    page.failed = false
                } catch(e) { page.dataSet=null; page.failed=true }
            }
        }
        onExited: code => {
            if (pending) { pending=false; if (page.visible) Qt.callLater(()=>page.refresh()) }
            else if (code!==0) { page.dataSet=null; page.failed=true }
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
        Action { objectName: "ioBack"; text: "‹ "+page.t("processes"); onClicked: page.back() }
        Action { objectName: "ioDisk"; text: page.t("storage"); chosen: !page.tcp; onClicked: { page.tcp=false; page.sort=0 } }
        Action { objectName: "ioTcp"; text: "TCP"; chosen: page.tcp; onClicked: { page.tcp=true; page.sort=0 } }
        Item { Layout.fillWidth: true }
        Repeater {
            model: [0,60,360,1440,10080]
            Action {
                required property int index
                required property int modelData
                objectName: "ioSpan"+modelData
                text: [page.t("liveIo"),"1h","6h","24h","7d"][index]
                chosen: page.span===modelData
                onClicked: page.jump(modelData,0)
            }
        }
    }
    RowLayout {
        visible: page.span>0
        Action { text: "‹"; Accessible.name: page.t("previous"); enabled: page.offset+page.span<10080; onClicked: page.jump(page.span,page.offset+page.span) }
        Caption { text: page.dataSet && page.span ? page.viewer.dateAt(page.dataSet.first)+"  –  "+page.viewer.dateAt(page.dataSet.last) : "" }
        Action { text: "›"; Accessible.name: page.t("next"); enabled: page.offset>0; onClicked: page.jump(page.span,page.offset-page.span) }
        Item { Layout.fillWidth: true }
        Action { text: page.t("now"); onClicked: page.jump(page.span,0) }
    }
    RowLayout {
        Caption {
            Layout.fillWidth: true
            font.bold: true
            color: page.viewer.accent
            text: page.frame ? (page.span ? page.t("peak") : page.t("liveIo"))+" · "+
                page.viewer.fmt("",page.frame.total_bps)+"  ·  "+
                Qt.locale(I18n.formatLocale).toString(new Date(page.frame.stamp),"dd MMM  HH:mm:ss") : ""
        }
        Caption { color: page.viewer.faint; text: page.frame ? page.t("matched")+" "+page.frame.observed+"  ·  "+page.frame.elapsed_ms+" ms" : "" }
        Action { text: page.t("refresh"); enabled: !request.running; onClicked: page.refresh() }
    }
    RowLayout {
        Caption { Layout.fillWidth: true; Layout.leftMargin: 10; text: page.t("program") }
        Caption { Layout.preferredWidth: 90; text: "PID" }
        Repeater {
            model: [page.t(page.tcp ? "received" : "diskRead"),page.t(page.tcp ? "sentBytes" : "diskWrite"),page.t("combined")]
            Action {
                required property int index
                required property string modelData
                Layout.preferredWidth: 128
                text: modelData+(chosen ? " ↓" : "")
                chosen: page.sort===(index+1)%3
                onClicked: page.sort=(index+1)%3
            }
        }
    }
    ListView {
        id: list
        Layout.fillHeight: true
        Layout.fillWidth: true
        clip: true
        spacing: 4
        model: page.rows
        delegate: Rectangle {
            id: line
            required property var modelData
            width: ListView.view.width
            height: 37
            color: page.viewer.tile
            radius: 5
            Rectangle {
                width: parent.width*Math.min(1,(line.modelData.input_bps+line.modelData.output_bps)/Math.max(1,page.frame ? page.frame.total_bps : 1))
                height: parent.height
                color: Qt.alpha(page.viewer.accent,0.16)
                radius: 5
            }
            RowLayout {
                anchors.fill: parent
                Caption { Layout.fillWidth: true; Layout.leftMargin: 10; text: line.modelData.name }
                Caption { Layout.preferredWidth: 90; text: String(line.modelData.pid) }
                Repeater {
                    model: [line.modelData.input_bps,line.modelData.output_bps,line.modelData.input_bps+line.modelData.output_bps]
                    Caption {
                        required property real modelData
                        Layout.preferredWidth: 128
                        horizontalAlignment: Text.AlignHCenter
                        text: page.viewer.fmt("",modelData)
                    }
                }
            }
        }
        Caption {
            visible: list.count===0
            width: parent.width-12
            anchors.centerIn: parent
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
            text: page.emptyMessage()
        }
    }
    Caption { visible: !!page.frame && page.frame.limited; text: page.t("ioLimited"); color: page.viewer.faint }
    Caption {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        color: page.viewer.faint
        text: page.t(page.span ? "ioPeak" : "ioLive")+" "+page.t(page.tcp ? "tcpHint" : "diskHint")
    }
}
