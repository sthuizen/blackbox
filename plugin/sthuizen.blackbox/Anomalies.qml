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
    signal inspect(string metric, int minute)
    property int span: 60
    property int offset: 0
    property bool details: false
    property bool failed: false
    property var report: null
    readonly property int ready: report ? report.baselines.filter(b=>b.threshold>=0 && b.observed>0).length : 0
    readonly property var rows: !report ? [] : details ? report.baselines : report.events
    spacing: 10
    function t(k) { return strings.t(k) }
    function base(metric) { return report?.baselines.find(b=>b.metric===metric) }
    function refresh(force=false) {
        if (request.running) return
        if (!force && report && report.last===Math.floor(Date.now()/60000)-1-offset) return
        request.command=[viewer.exe,"--anomalies",String(span),String(offset)]
        request.running=true
    }
    function jump(size,back) {
        if (request.running) return
        span=size
        offset=Math.max(0,Math.min(43200-size,back))
        report=null
        failed=false
        refresh()
    }
    function valid(d) {
        let n=x=>Number.isSafeInteger(x) && x>=0
        if (!d || !n(d.first) || !n(d.last) || d.last>=100000000 || d.last-d.first+1!==span ||
            d.baseline_first!==d.first-1440 || !n(d.recorded) || d.recorded>span || !n(d.total) ||
            !Array.isArray(d.baselines) || d.baselines.length!==viewer.fields.length ||
            !Array.isArray(d.events) || d.events.length!==Math.min(200,d.total)) return false
        return d.baselines.every((b,i)=>b && b.metric===viewer.fields[i] && n(b.samples) && b.samples<=1440 &&
            n(b.observed) && b.observed<=span && n(b.flagged) && b.flagged<=b.observed &&
            [b.median,b.mad,b.p95,b.threshold].every(x=>b.samples<60 ? x===-1 : n(x))) &&
            d.events.every(e=>e && viewer.fields.includes(e.metric) && [e.first,e.minute,e.last,e.peak].every(n) &&
                e.first>=d.first && e.first<=e.minute && e.minute<=e.last && e.last<=d.last)
    }
    Process {
        id: request
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    let d=JSON.parse(text.slice(0,80000))
                    if (!page.valid(d)) throw Error()
                    page.report=d
                    page.failed=false
                } catch(e) { page.report=null; page.failed=true }
            }
        }
        onExited: code=>{ if (code!==0) {page.report=null;page.failed=true} }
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
        Action { objectName: "anomalyBack"; text: "‹ "+page.t("incidents"); onClicked: page.back() }
        Action { objectName: "anomalyEvents"; text: page.t("anomalies"); chosen: !page.details; onClicked: page.details=false }
        Action { objectName: "anomalyStats"; text: page.t("baselines"); chosen: page.details; onClicked: page.details=true }
        Item { Layout.fillWidth: true }
        Repeater {
            model: [15,60,360,1440]
            Action {
                required property int index
                required property int modelData
                objectName: "anomalySpan"+modelData
                text: ["15m","1h","6h","24h"][index]
                chosen: page.span===modelData
                enabled: !request.running
                onClicked: page.jump(modelData,0)
            }
        }
    }
    RowLayout {
        Action { text: "‹"; Accessible.name: page.t("previous"); enabled: !request.running && page.offset+page.span<43200; onClicked: page.jump(page.span,page.offset+page.span) }
        Caption { text: page.report ? page.viewer.dateAt(page.report.first)+"  –  "+page.viewer.dateAt(page.report.last) : "" }
        Action { text: "›"; Accessible.name: page.t("next"); enabled: !request.running && page.offset>0; onClicked: page.jump(page.span,page.offset-page.span) }
        Item { Layout.fillWidth: true }
        Action { text: page.t("now"); enabled: !request.running; onClicked: page.jump(page.span,0) }
        Action { text: page.t("refresh"); enabled: !request.running; onClicked: page.refresh(true) }
    }
    Caption {
        color: page.viewer.accent
        font.bold: true
        Layout.fillWidth: true
        text: page.report ? !page.ready ? page.t("anomalyWaiting").arg(page.report.recorded).arg(page.span) : page.t("anomalyCount").arg(page.report.total).arg(page.report.recorded).arg(page.span).arg(page.ready) : ""
    }
    RowLayout {
        Repeater {
            model: page.details ? ["metricName","samples","median","p95","triggerAt","flagMinutes"] :
                ["peakTime","metricName","runLength","median","triggerAt","peak"]
            Caption {
                required property string modelData
                Layout.fillWidth: true
                Layout.preferredWidth: modelData==="peakTime" ? 150 : 108
                horizontalAlignment: Text.AlignHCenter
                text: page.t(modelData)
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
        delegate: Controls.AbstractButton {
            id: item
            objectName: "anomalyRow"
            required property var modelData
            readonly property var ref: page.base(modelData.metric)
            width: ListView.view.width
            height: 36
            enabled: !page.details
            hoverEnabled: true
            onClicked: page.inspect(modelData.metric,modelData.minute)
            background: Rectangle {
                color: item.enabled && (item.hovered || item.visualFocus) ? Qt.tint(page.viewer.tile,Qt.alpha(page.viewer.accent,0.17)) : page.viewer.tile
                radius: 5
            }
            contentItem: RowLayout {
                Repeater {
                    model: {
                        let r=item.modelData, b=item.ref, k=r.metric
                        if (!b) return []
                        let fmt=x=>page.viewer.fmt(k,x)
                        return page.details ? [page.t(k),String(b.samples),fmt(b.median),fmt(b.p95),fmt(b.threshold),b.threshold<0 || !b.observed ? "—" : String(b.flagged)] :
                            [page.viewer.dateAt(r.minute),page.t(k),String(r.last-r.first+1),fmt(b.median),fmt(b.threshold),fmt(r.peak)]
                    }
                    Caption {
                        required property int index
                        required property string modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: !page.details && index===0 ? 150 : 108
                        horizontalAlignment: Text.AlignHCenter
                        color: index===5 && !page.details ? page.viewer.accent : page.viewer.ink
                        font.bold: index===5 && !page.details
                        text: modelData
                    }
                }
            }
        }
    }
    Caption {
        visible: !list.count
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        horizontalAlignment: Text.AlignHCenter
        text: page.t(page.failed ? "anomalyError" : !page.report ? "loading" : !page.report.recorded ? "anomalyEmpty" :
            !page.ready ? "anomalyLearning" : "anomalyClear")
    }
    Caption {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        color: page.viewer.faint
        text: page.t(page.details ? "baselineHint" : "anomalyHint")+(page.report?.total>200 && !page.details ? " "+page.t("anomalyCap") : "")
    }
}
