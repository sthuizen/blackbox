import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import Quickshell.Io
import qs.Commons

ColumnLayout {
    id: page
    required property var viewer
    required property var strings
    property string agent: "omarchy-agent"
    property var events: []
    property var current: null
    property bool nativeRoute: false
    property bool nativeActive: false
    property string preview: ""
    property bool confirm: false
    property string feedback: ""
    spacing: 10
    onVisibleChanged: if (!visible) confirm = false
    function refresh() {
        if (scan.running || history.running) return
        events = []
        current = null
        preview = ""
        confirm = false
        feedback = ""
        nativeRoute = false
        scan.running = true
    }
    function valid(e) {
        let num = Number.isSafeInteger
        return e && ["crash","oom","oomd","shutdown","unconfirmed"].includes(e.kind) &&
            num(e.at) && e.at > 0 && e.at <= 6000000000 && num(e.pid) && e.pid >= 0 && e.pid <= 4194304 &&
            num(e.signal) && e.signal >= 0 && e.signal <= 64 &&
            typeof e.name === "string" && /^[A-Za-z0-9._+-]{0,64}$/.test(e.name)
    }
    function label(e) {
        return new Date(e.at*1000).toISOString().slice(0,19).replace("T"," ")+" UTC  ·  "+
            strings.t(e.kind)+(e.name ? "  ·  "+e.name : "")+(e.pid ? "  PID "+e.pid : "")
    }
    function select(e) {
        if (!valid(e) || history.running) return
        current = e
        confirm = false
        preview = ""
        feedback = ""
        let cmd = [viewer.exe,"--evidence",String(e.at),"5"]
        if (e.pid) cmd.push(String(e.pid))
        history.command = cmd
        history.running = true
    }
    function describe(d) {
        let num = Number.isSafeInteger
        let e = current
        if (!e || !d || d.at !== e.at || d.pid !== e.pid || d.minutes !== 5 ||
            d.first !== Math.floor(e.at/60)-5 || !num(d.warnings) || d.warnings < -1 || d.warnings > 51 ||
            !Array.isArray(d.samples) || d.samples.length > 5) throw Error()
        let lines = [strings.t(e.kind)+" · "+new Date(e.at*1000).toISOString()+
            (e.pid ? " · PID "+e.pid+" · "+strings.t("signal")+" "+(e.signal || "—") : "")]
        lines.push(strings.t("coverage")+" "+d.samples.length+" / 5 min")
        function field(n,unit,scale) {
            if (!num(n) || n < -1) throw Error()
            return n < 0 ? "—" : (scale ? (n/scale).toFixed(1) : n)+unit
        }
        for (let r of d.samples) {
            if (!r || !num(r.minute) || r.minute < d.first || r.minute >= d.first+5) throw Error()
            lines.push(new Date(r.minute*60000).toISOString().slice(0,16).replace("T"," ")+" UTC   "+
                "CPU "+field(r.cpu,"%")+"   RAM "+field(r.ram,"%")+"   GPU "+field(r.gpu,"%")+
                "   "+field(r.temp,"°C")+"   R "+field(r.rd," MiB/s",1048576)+"   W "+field(r.wr," MiB/s",1048576))
        }
        if (e.pid) {
            let m = d.matching
            if (m && num(m.seen) && m.seen > 0 && m.seen <= 5) {
                lines.push(strings.t("pidPeak")+" "+m.seen+" / 5 min · CPU "+field(m.cpu_bp,"%",100)+
                    " · RSS "+field(m.rss_kib," MiB",1024))
                lines.push(strings.t("reuse"))
            } else lines.push(strings.t("noPid"))
        }
        lines.push(strings.t("warnings")+" "+(d.warnings < 0 ? "—" : d.warnings === 51 ? "51+" : d.warnings))
        if (e.kind === "unconfirmed") lines.push(strings.t("inconclusive"))
        if (nativeRoute) lines.push("",strings.t(e.kind === "crash" ? "crashPrompt" : "eventPrompt"))
        return lines.join("\n")
    }
    Process {
        id: scan
        command: [page.viewer.exe,"--crashes","1440"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    if (text.length > 64000) throw Error()
                    let d = JSON.parse(text)
                    if (!Array.isArray(d.events) || d.events.length > 200 || !d.events.every(e=>page.valid(e)) ||
                        (d.previous_boot !== null && !page.valid(d.previous_boot))) throw Error()
                    page.nativeRoute = d.route === "omarchy"
                    page.nativeActive = d.watcher === true
                    page.events = d.previous_boot ? d.events.concat([d.previous_boot]) : d.events
                    if (page.events.length) page.select(page.events[0])
                    else page.feedback = "noCrashes"
                } catch(e) { page.feedback = "journalFailure" }
            }
        }
        onExited: code => { if (code !== 0) page.feedback = "journalFailure" }
    }
    Process {
        id: history
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    if (text.length > 16000) throw Error()
                    page.preview = page.describe(JSON.parse(text))
                } catch(e) { page.feedback = "historyError" }
            }
        }
        onExited: code => { if (code !== 0) { page.preview = ""; page.feedback = "historyError" } }
    }
    Process {
        id: handoff
        onExited: code => page.feedback = code === 0 ? "agentOpened" : "agentError"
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
        implicitHeight: 34
        implicitWidth: title.implicitWidth+24
        opacity: enabled ? 1 : 0.45
        hoverEnabled: true
        background: Rectangle {
            color: action.hovered ? Qt.tint(page.viewer.paper,Qt.alpha(page.viewer.accent,0.22)) : page.viewer.tile
            border.width: action.visualFocus ? 1 : 0
            border.color: page.viewer.accent
            radius: 6
        }
        contentItem: Caption { id: title; text: action.text; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
    }
    RowLayout {
        Caption { text: page.strings.t("journalTitle"); font.bold: true; Layout.fillWidth: true }
        Caption { text: page.strings.t(page.nativeActive ? "watcher" : "localJournal"); color: page.viewer.faint }
        Action { text: page.strings.t("refresh"); enabled: !scan.running && !history.running && !page.confirm; onClicked: page.refresh() }
    }
    Controls.ComboBox {
        id: picker
        objectName: "crashSelect"
        Layout.fillWidth: true
        implicitHeight: 38
        model: page.events.map(e=>page.label(e))
        enabled: page.events.length > 0 && !history.running && !page.confirm
        palette.window: page.viewer.paper
        palette.base: page.viewer.paper
        palette.text: page.viewer.ink
        palette.windowText: page.viewer.ink
        palette.buttonText: page.viewer.ink
        palette.highlight: page.viewer.accent
        palette.highlightedText: page.viewer.paper
        background: Rectangle { color: page.viewer.tile; radius: 6 }
        contentItem: Caption {
            leftPadding: 10
            verticalAlignment: Text.AlignVCenter
            text: page.current ? page.label(page.current) : page.strings.t(scan.running ? "loading" : "noCrashes")
        }
        onActivated: i => page.select(page.events[i])
    }
    Caption { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: page.viewer.faint; text: page.strings.t("previewHint") }
    Controls.ScrollView {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Controls.TextArea {
            id: output
            readOnly: true
            textFormat: TextEdit.PlainText
            text: page.preview
            selectByMouse: true
            color: page.viewer.ink
            font.family: "monospace"
            padding: 12
            wrapMode: TextEdit.Wrap
            background: Rectangle { color: page.viewer.tile; radius: 6 }
        }
    }
    Caption {
        Layout.fillWidth: true
        visible: page.confirm || !!page.feedback
        wrapMode: Text.WordWrap
        text: page.confirm ? page.strings.t("agentConsent") : page.feedback ? page.strings.t(page.feedback) : ""
    }
    RowLayout {
        Action { text: page.strings.t("copy"); enabled: !!page.preview; onClicked: { output.selectAll(); output.copy(); output.deselect(); page.feedback = "copied" } }
        Item { Layout.fillWidth: true }
        Action { visible: page.confirm; text: page.strings.t("cancel"); onClicked: page.confirm = false }
        Action {
            objectName: "askAgent"
            visible: page.nativeRoute
            enabled: !!page.preview && !handoff.running && !history.running
            text: page.strings.t(page.confirm ? "share" : "diagnose")
            onClicked: {
                if (!page.confirm) { page.confirm = true; return }
                page.confirm = false
                handoff.command = [page.agent,"--pick","--prompt",page.preview]
                handoff.running = true
            }
        }
    }
}
