import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Kit

Item {
    id: root
    property var shell: null
    property string exe: Quickshell.env("HOME") + "/.local/bin/blackbox"
    readonly property color ink: Commons.Color.foreground
    readonly property color paper: Commons.Color.background
    readonly property color accent: Commons.Color.accent
    readonly property color tile: Qt.tint(paper, Qt.alpha(ink, 0.065))
    readonly property color faint: Qt.tint(paper, Qt.alpha(ink, 0.68))
    readonly property var fields: ["cpu","ram","gpu","temp","power","rx","tx","rd","wr"]
    readonly property var windows: [60, 360, 1440, 10080, 43200]
    property int tab: 0
    property int span: 60
    property int offset: 0
    property int cutoff: Math.floor(Date.now()/60000)
    property int metric: 0
    property int cursor: -1
    property bool held: false
    property bool activeUnit: false
    property bool failedUnit: false
    property bool atLogin: false
    property bool loaded: false
    property bool archiveError: false
    property string note: ""
    property var points: []
    property string summary: ""
    property int limit: 90
    property string systemctl: "systemctl"
    property bool refreshPending: false
    readonly property int index: cursor===-2 ? -1 : cursor >= 0 && cursor < points.length ? cursor : points.length - 1
    readonly property var point: index < 0 ? null : points[index]
    readonly property int step: Math.ceil(span/240)
    readonly property string field: fields[metric]
    Commons.Translations { id: tr; directory: Qt.resolvedUrl("i18n") }
    property bool tracking: false
    property bool anomalyVisible: false
    property int inspectMinute: -1
    property int exportParent: 1
    function openExport(first,last) {
        exportParent=tab
        tab=9
        exportPage.start(first,last)
    }
    property int returnTab: 0
    property int fixedEnd: 0
    function replay(at,key,width) {
        if (at<1 || at>Math.floor(Date.now()/(width===0 ? 1000 : 60000))) return
        returnTab=tab
        tab=8
        replayPage.start(at,key,width)
    }
    function incidentAt(area) {
        let lines=area.text.split("\n")
        let line=lines[area.text.slice(0,area.cursorPosition).split("\n").length-1] || ""
        if (!/^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]+)?Z /.test(line)) return 0
        let stamp=Date.parse(line.split(" ")[0])
        return Number.isFinite(stamp) ? Math.floor(stamp/60000) : 0
    }
    function incidentKey(area) {
        let line=area.text.split("\n")[area.text.slice(0,area.cursorPosition).split("\n").length-1] || ""
        for (let pair of [["CPU temperature","temp"],["CPU ","cpu"],["GPU ","gpu"],["RAM ","ram"],["Disk reads","rd"],["Disk writes","wr"]]) {
            if (line.includes(pair[0])) return pair[1]
        }
        return "cpu"
    }
    function zoom(size,fraction) {
        let n=Math.max(5,Math.min(43200,Math.round(size)))
        if (n===span) return
        let f=Math.max(0,Math.min(1,fraction))
        let anchor=cutoff-span+1+Math.min(span-1,Math.floor(f*span))
        let end=anchor+n-1-Math.min(n-1,Math.floor(f*n))
        let now=Math.floor(Date.now()/60000)
        let keep=held && point ? Math.max(cutoff-span+1,point.minute) : -1
        jump(n,now-end,true)
        if (keep>=cutoff-span+1 && keep<=cutoff) inspectMinute=keep
    }
    function pivot() {
        return held && point ? Math.max(0,(point.minute-cutoff+span-1+step/2)/span) : 0.5
    }
    function inspectAt(key,minute) {
        tab=0
        metric=fields.indexOf(key)
        jump(60,Math.floor(Date.now()/60000)-minute-30,true)
        inspectMinute=minute
    }
    property bool ioVisible: false
    property bool exploring: false
    function showHistory(name) {
        exploring = true
        let end = held && point ? lastMinute : Math.floor(Date.now()/60000)
        if (frame && (held || name)) end = Math.floor(frame.stamp/60000)
        explorer.start(name, end)
    }
    property bool memoryRank: false
    property var leaders: null
    readonly property var frame: leaders ? (memoryRank ? leaders.ram : leaders.cpu) : null
    property int firstMinute: 0
    property int lastMinute: 0
    function trackingMode(mode) {
        if (monitor.running) return
        monitor.command = mode ? [exe,"--process-monitor",mode] : [exe,"--process-monitor"]
        monitor.running = true
    }
    function validFrame(f) {
        return f === null || (f && Number.isSafeInteger(f.score) && f.score >= 0 && f.score <= 100 &&
            Number.isSafeInteger(f.stamp) && f.stamp > 0 && f.stamp < 6000000000000 &&
            Array.isArray(f.rows) && f.rows.length <= 5 && f.rows.every(r => r &&
                typeof r.name === "string" && /^[A-Za-z0-9._+-]{1,64}$/.test(r.name) &&
                Number.isSafeInteger(r.pid) && r.pid > 0 && Number.isSafeInteger(r.rss_kib) && r.rss_kib >= 0 &&
                Number.isSafeInteger(r.cpu_bp) && r.cpu_bp >= -1 && r.cpu_bp <= 10000))
    }
    Process {
        id: monitor
        stdout: StdioCollector {
            onStreamFinished: {
                if (["on","off"].includes(text.trim())) root.tracking = text.trim() === "on"
                else root.note = "error"
            }
        }
        onExited: code => { if (code !== 0) root.note = "error" }
    }
    Process {
        id: tasks
        property bool pending: false
        stdout: StdioCollector {
            onStreamFinished: {
                if (tasks.pending || root.tab !== 3) return
                try {
                    let data = JSON.parse(text.slice(0,8192))
                    if (!root.validFrame(data.cpu) || !root.validFrame(data.ram)) throw Error()
                    root.leaders = data
                } catch(e) { root.leaders = null; root.note = "error" }
            }
        }
        onExited: code => {
            if (tasks.pending) { tasks.pending = false; Qt.callLater(root.refresh) }
            else if (code !== 0 && root.tab === 3) { root.leaders = null; root.note = "error" }
        }
    }
    property bool desktopAlerts: false
    property bool alertsReady: false
    property string events: ""
    Process {
        id: alertPolicy
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    let a = JSON.parse(text.slice(0,512))
                    if (typeof a.desktop !== "boolean" || !Number.isSafeInteger(a.hold) ||
                        a.hold < 1 || a.hold > 3600 || !Number.isSafeInteger(a.cooldown) ||
                        a.cooldown < 10 || a.cooldown > 86400) throw Error()
                    root.desktopAlerts = a.desktop
                    holdBox.value = a.hold
                    cooldownBox.value = a.cooldown
                    root.alertsReady = true
                } catch(e) { root.note = "error" }
            }
        }
        onExited: code => {
            if (code !== 0) root.note = "error"
            else if (command.length === 5 && root.note !== "error") root.note = "saved"
        }
    }
    Process {
        id: eventList
        command: [root.exe, "--incidents", "1440"]
        stdout: StdioCollector { onStreamFinished: root.events = text.slice(0,64000).trim() }
        onExited: code => { if (code !== 0) { root.events = ""; root.note = "error" } }
    }
    Process {
        id: testAlert
        command: [root.exe, "--test-alert"]
        onExited: code => root.note = code === 0 ? "sent" : "notifyFailed"
    }
    function open(payload) {
        window.visible = true
        if (tab === 5) crashPage.refresh()
        if (tab === 7) bootPage.refresh()
        note = ""
        settings.running = true
        alertsReady = false
        alertPolicy.command = [exe, "--alerts"]
        alertPolicy.running = true
        refresh()
    }
    function close() { window.visible = false }
    function refresh() {
        if (!window.visible) return
        status.running = true
        trackingMode("")
        if (tab === 1 && anomalyVisible) { anomalyPage.refresh(); return }
        if (tab === 7 || tab === 8 || tab === 9) return
        if (tab === 6) { hardwarePage.refresh(); return }
        if (tab === 5) return
        if (tab === 4) { eventList.running = true; return }
        if (tab === 3 && ioVisible) { ioPage.refresh(); return }
        if (tab === 3 && exploring) { explorer.refresh(false); return }
        if (tab === 3) {
            if (tasks.running) { tasks.pending = true; return }
            lastMinute = held && point ? Math.min(cutoff,point.minute+step-1) : Math.floor(Date.now()/60000)
            firstMinute = held && point ? Math.max(cutoff-span+1,point.minute) : lastMinute-1
            tasks.command = [exe,"--processes",String(firstMinute),String(lastMinute-firstMinute+1)]
            tasks.running = true
            return
        }
        if (tab === 2 || held) return
        if (query.running) { refreshPending = true; return }
        let now=Math.floor(Date.now()/60000)
        if (fixedEnd>0) offset=Math.max(0,Math.min(43200-span,now-fixedEnd))
        cutoff = now - offset
        query.report = tab === 1
        query.command = [exe, query.report ? "--report" : "--timeline", String(span), String(offset)]
        query.running = true
    }
    function jump(size, back, freeze=false) {
        inspectMinute = -1
        span = size
        offset = Math.max(0, Math.min(43200-size, back))
        cutoff = Math.floor(Date.now()/60000)-offset
        fixedEnd = freeze || offset>0 ? cutoff : 0
        held = false
        cursor = -1
        points = []
        summary = ""
        refresh()
    }
    function controlUnit(action) {
        if (change.running) return
        note = ""
        change.command = [root.systemctl, "--user", action, "blackbox.service"]
        change.running = true
    }
    function fmt(key, n) {
        if (typeof n !== "number" || !isFinite(n) || n < 0) return "—"
        if (key === "temp") return I18n.formatNumber(n) + "°C"
        if (key === "power") return I18n.formatNumber(n/1000,1) + " W"
        if (["cpu","ram","gpu"].includes(key)) return I18n.formatNumber(n) + "%"
        let unit = 0
        while (n >= 1024 && unit < 3) { n /= 1024; ++unit }
        return I18n.formatNumber(n, unit && n < 10 ? 1 : 0) + [" B/s"," KiB/s"," MiB/s"," GiB/s"][unit]
    }
    function dateAt(m) {
        return Qt.locale(I18n.formatLocale).toString(new Date(m*60000), "dd MMM  HH:mm")
    }
    function clean(rows) {
        if (!Array.isArray(rows) || rows.length > 241) return []
        return rows.filter(r => r && Number.isSafeInteger(r.minute) && r.minute > 0 &&
            r.minute < 100000000 && fields.every(k => Number.isSafeInteger(r[k]) && r[k] >= -1))
    }
    function peak() {
        let high = -1
        for (let p of points) high = Math.max(high,p[field])
        return high
    }
    onPointsChanged: chart.requestPaint()
    onLimitChanged: chart.requestPaint()
    onMetricChanged: chart.requestPaint()
    onAccentChanged: chart.requestPaint()
    onInkChanged: chart.requestPaint()

    Timer { interval: 10000; repeat: true; running: window.visible; onTriggered: root.refresh() }
    Process {
        id: status
        command: [root.systemctl,"--user","show","blackbox.service","-p","ActiveState","-p","UnitFileState"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.activeUnit = text.includes("ActiveState=active")
                root.failedUnit = text.includes("ActiveState=failed")
                root.atLogin = text.includes("UnitFileState=enabled")
                if (root.shell && root.shell.bar && typeof root.shell.bar.moduleWidgets === "function") {
                    let widgets = root.shell.bar.moduleWidgets("sthuizen.blackbox")
                    for (let widget of widgets) if (widget) widget.recording = root.activeUnit
                }
            }
        }
    }
    Process {
        id: change
        onExited: code => {
            root.note = code === 0 ? "" : "error"
            root.refresh()
        }
    }
    Process {
        id: settings
        command: [root.exe, "--settings"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    let p = JSON.parse(text.slice(0,512))
                    if (![p.interval,p.days,p.threshold].every(Number.isSafeInteger) ||
                        p.interval < 100 || p.interval > 60000 || p.days < 1 || p.days > 30 ||
                        p.threshold < 1 || p.threshold > 100) throw Error("Invalid settings")
                    intervalBox.value = p.interval
                    daysBox.value = p.days
                    pctBox.value = p.threshold
                    root.limit = p.threshold
                    root.loaded = true
                } catch(e) { root.note = "error" }
            }
        }
    }
    Process {
        id: save
        command: [root.exe, "--configure", String(intervalBox.value), String(daysBox.value), String(pctBox.value)]
        onExited: code => {
            root.note = code === 0 ? "saved" : "error"
            if (code === 0) settings.running = true
        }
    }
    Process {
        id: query
        property bool report: false
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.refreshPending || root.held) return
                root.archiveError = false
                if (query.report) root.summary = text.slice(0, 250000)
                else {
                    try { root.points = root.clean(JSON.parse(text.slice(0, 120000))) }
                    catch (e) { root.points = [] }
                    if (root.inspectMinute>=0 && root.tab===0) {
                        root.cursor=root.points.findIndex(p=>p.minute<=root.inspectMinute && p.minute+root.step>root.inspectMinute)
                        root.held=root.cursor>=0
                        root.inspectMinute=-1
                        chart.requestPaint()
                    }
                }
            }
        }
        onExited: code => {
            if (root.refreshPending) {
                root.refreshPending = false
                Qt.callLater(root.refresh)
            } else if (code !== 0) {
                root.points = []
                root.summary = ""
                root.archiveError = true
            }
        }
    }
    component Label: Text {
        textFormat: Text.PlainText
        color: root.ink
        font.family: Style.font.family
        font.pixelSize: Style.font.subtitle
        elide: Text.ElideRight
    }
    component Chip: Controls.AbstractButton {
        id: chip
        property bool chosen: false
        property bool primary: false
        implicitHeight: 34
        implicitWidth: caption.implicitWidth + 24
        opacity: enabled ? 1 : 0.45
        hoverEnabled: true
        background: Rectangle {
            radius: 6
            color: chip.primary ? root.accent : chip.chosen || chip.hovered ? Qt.tint(root.paper, Qt.alpha(root.accent,0.22)) : root.tile
            border.width: chip.visualFocus || chip.chosen ? 1 : 0
            border.color: root.accent
        }
        contentItem: Label {
            id: caption
            text: chip.text
            font.bold: chip.chosen || chip.primary
            color: chip.primary ? root.paper : root.ink
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }
    component NumberBox: Controls.SpinBox {
        editable: true
        implicitWidth: 160
        implicitHeight: 36
        locale: Qt.locale(I18n.formatLocale)
        palette.base: root.tile
        palette.text: root.ink
        palette.buttonText: root.ink
        palette.button: root.tile
        palette.highlight: root.accent
        background: Rectangle { radius: 6; color: root.tile }
        contentItem: TextInput {
            text: parent.textFromValue(parent.value, parent.locale)
            color: root.ink
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            readOnly: !parent.editable
            validator: parent.validator
            selectByMouse: true
        }
    }
    FloatingWindow {
        id: window
        visible: false
        title: "Blackbox"
        color: root.paper
        implicitWidth: 920
        implicitHeight: 670
        minimumSize: Qt.size(420,360)
        onVisibleChanged: if (!visible) { if (root.tab===9) root.tab=root.exportParent; replayPage.playing=false; crashPage.confirm = false; if (root.shell) root.shell.hide("sthuizen.blackbox") }
        Shortcut { sequence: "Escape"; onActivated: root.close() }
        Shortcut { sequence: "Ctrl+R"; onActivated: root.tab === 7 ? bootPage.refresh() : root.refresh() }
        Rectangle {
            anchors.fill: parent
            color: root.paper
            ColumnLayout {
                readonly property real inset: parent.width < 710 ? 12 : 22
                x: inset
                y: inset
                readonly property real availableWidth: Math.max(1, parent.width - inset * 2)
                readonly property real availableHeight: Math.max(1, parent.height - inset * 2)
                scale: Math.min(1, availableWidth / 662, availableHeight / 536)
                transformOrigin: Item.TopLeft
                width: availableWidth / scale
                height: availableHeight / scale
                spacing: 14
                RowLayout {
                    spacing: 12
                    Label { text: "Blackbox"; font.pixelSize: Style.font.display; font.bold: true }
                    Rectangle { width: 9; height: 9; radius: 5; color: root.failedUnit ? Commons.Color.urgent : root.activeUnit ? root.accent : root.faint }
                    Label { text: tr.t(root.failedUnit ? "failed" : root.activeUnit ? "active" : "stopped"); color: root.faint }
                    Item { Layout.fillWidth: true }
                    Chip { text: tr.t("live"); onClicked: Quickshell.execDetached(["xdg-terminal-exec","--",root.exe,"--dashboard"]) }
                    Chip { objectName: "run"; text: tr.t(root.activeUnit ? "stop" : "start"); primary: !root.activeUnit; enabled: !change.running; onClicked: root.controlUnit(root.activeUnit ? "stop" : "start") }
                    Chip { text: "×"; Accessible.name: tr.t("close"); onClicked: root.close() }
                }
                RowLayout {
                    spacing: 6
                    Repeater {
                        model: ["timeline","incidents","settings","processes","alerts","crashes","hardware","boot"]
                        Chip {
                            required property string modelData
                            required property int index
                            objectName: modelData
                            Layout.preferredWidth: implicitWidth - 7
                            text: tr.t(modelData)
                            chosen: root.tab === index
                            onClicked: {
                                root.anomalyVisible = false
                                root.inspectMinute = -1
                                root.ioVisible = false
                                root.exploring = false
                                if (index === 3) {
                                    root.memoryRank = root.metric === 1
                                    root.leaders = null
                                } else if (index !== 0 || root.tab !== 3) {
                                    root.held = false
                                    root.cursor = -1
                                }
                                root.tab = index
                                if (index === 5) crashPage.refresh()
                                if (index === 7) bootPage.refresh()
                                root.note = ""
                                root.refresh()
                            }
                        }
                    }
                    Item { Layout.fillWidth: true }
                    Label { text: root.note ? tr.t(root.note) : ""; color: root.note === "error" ? Commons.Color.urgent : root.faint; Layout.maximumWidth: Math.max(0,parent.width-665) }
                }
                Rectangle { Layout.fillWidth: true; height: 1; color: root.tile }
                RowLayout {
                    visible: root.tab < 2 && !root.anomalyVisible
                    spacing: 5
                    Repeater {
                        model: ["1h","6h","24h","7d","30d"]
                        Chip {
                            required property string modelData
                            required property int index
                            text: modelData
                            chosen: root.span === root.windows[index]
                            onClicked: root.jump(root.windows[index],0)
                        }
                    }
                    Item { Layout.fillWidth: true }
                    Chip { text: "‹"; Accessible.name: tr.t("previous"); enabled: root.offset + root.span < 43200; onClicked: root.jump(root.span,root.offset+root.span) }
                    Label { text: root.dateAt(root.cutoff); color: root.faint }
                    Chip { text: "›"; Accessible.name: tr.t("next"); enabled: root.offset > 0; onClicked: root.jump(root.span,root.offset-root.span) }
                    Chip { text: tr.t("now"); onClicked: root.jump(root.span,0) }
                }
                ColumnLayout {
                    visible: root.tab === 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10
                    GridLayout {
                        columns: 3
                        rowSpacing: 5
                        columnSpacing: 6
                        Layout.fillWidth: true
                        Repeater {
                            model: root.fields
                            Controls.AbstractButton {
                                id: metricBtn
                                required property string modelData
                                required property int index
                                Layout.fillWidth: true
                                Layout.preferredWidth: 190
                                implicitHeight: 43
                                hoverEnabled: true
                                onClicked: root.metric = index
                                background: Rectangle {
                                    color: metricBtn.index === root.metric || metricBtn.hovered ? Qt.tint(root.paper,Qt.alpha(root.accent,0.18)) : root.tile
                                    border.color: root.accent
                                    border.width: metricBtn.index === root.metric || metricBtn.visualFocus ? 1 : 0
                                    radius: 6
                                }
                                contentItem: RowLayout {
                                    Label { Layout.leftMargin: 12; text: tr.t(metricBtn.modelData); color: root.faint }
                                    Item { Layout.fillWidth: true }
                                    Label {
                                        Layout.rightMargin: 12
                                        font.bold: true
                                        font.pixelSize: Style.font.heading
                                        text: root.point ? root.fmt(metricBtn.modelData,root.point[metricBtn.modelData]) : "—"
                                    }
                                }
                            }
                        }
                    }
                    RowLayout {
                        Label { text: tr.t(root.field); font.bold: true; font.pixelSize: Style.font.heading }
                        Label { text: root.point ? root.dateAt(Math.max(root.cutoff-root.span+1,root.point.minute)) : (root.cursor===-2 ? tr.t("minuteGap") : ""); color: root.faint }
                        Item { Layout.fillWidth: true }
                        Chip { objectName: "zoomOut"; text: "−"; Accessible.name: tr.t("zoomOut"); enabled: root.span<43200; onClicked: root.zoom(root.span*2,root.pivot()) }
                        Label { text: root.span%1440===0 ? root.span/1440+"d" : root.span%60===0 ? root.span/60+"h" : root.span+"m" }
                        Chip { objectName: "zoomIn"; text: "+"; Accessible.name: tr.t("zoomIn"); enabled: root.span>5; onClicked: root.zoom(root.span/2,root.pivot()) }
                        Chip {
                            objectName: "openReplay"
                            text: tr.t("replay")
                            enabled: !!root.point
                            onClicked: {
                                let start=Math.max(root.cutoff-root.span+1,root.point.minute)
                                root.replay(start,root.field,Math.min(root.cutoff,root.point.minute+root.step-1)-start+1)
                            }
                        }
                        Item { Layout.fillWidth: true }
                        Label { text: tr.t("peak") + "  " + root.fmt(root.field,root.peak()); font.bold: true }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 8
                        color: root.tile
                        Canvas {
                            id: chart
                            anchors.fill: parent
                            anchors.margins: 12
                            function xpos(m) {
                                return Math.max(0, Math.min(1, (m-root.cutoff+root.span-1)/root.span))
                            }
                            onPaint: {
                                let ctx = getContext("2d")
                                ctx.reset()
                                ctx.fillStyle = Qt.alpha(root.ink,0.09)
                                for (let i=1; i<=4; ++i) ctx.fillRect(0, Math.floor(height*i/4)-1,width,1)
                                let high = ["cpu","ram","gpu"].includes(root.field) ? 100 : Math.max(1,root.peak())

                                for (let j=0; j<root.points.length; ++j) {
                                    let p = root.points[j], n = p[root.field]
                                    if (n < 0) continue
                                    let x = xpos(p.minute)*width
                                    let bar = Math.max(1,chart.xpos(p.minute+root.step)*width-x-1)
                                    let h = Math.max(2, Math.min(height,n/high*height))
                                    let flagged = (["cpu","ram","gpu"].includes(root.field) && n >= root.limit)
                                        || (root.field === "temp" && n >= 90)
                                        || (["rd","wr"].includes(root.field) && n >= 104857600)
                                    ctx.fillStyle = j === root.index ? root.ink : flagged ? Commons.Color.urgent : root.accent
                                    ctx.fillRect(x,height-h,Math.min(width-x,bar),h)
                                }
                            }
                            Rectangle {
                                visible: selection.pressed && Math.abs(selection.mouseX-selection.begin)>5
                                x: Math.min(selection.mouseX,selection.begin)
                                width: Math.abs(selection.mouseX-selection.begin)
                                height: parent.height
                                color: Qt.alpha(root.accent,0.22)
                                border.color: root.accent
                            }
                            MouseArea {
                                id: selection
                                objectName: "chartSelection"
                                anchors.fill: parent
                                hoverEnabled: true
                                property real begin: 0
                                function minute(x) {
                                    return root.cutoff-root.span+1+Math.min(root.span-1,Math.max(0,Math.floor(x*root.span/width)))
                                }
                                function pick(x) {
                                    let at=minute(x)
                                    let match=root.points.findIndex(p=>p.minute<=at && p.minute+root.step>at)
                                    root.cursor=match<0 ? -2 : match
                                    chart.requestPaint()
                                }
                                onWheel: wheel=>{
                                    if (wheel.angleDelta.y) root.zoom(root.span*(wheel.angleDelta.y>0 ? 0.5 : 2),wheel.x/width)
                                }
                                onPressed: mouse=>{ begin=mouse.x }
                                onPositionChanged: mouse=>{ if (!pressed && !root.held) pick(mouse.x) }
                                onExited: if (!root.held) { root.cursor = -1; chart.requestPaint() }
                                onReleased: mouse=>{
                                    if (Math.abs(mouse.x-begin)>5) {
                                        let first=minute(Math.min(mouse.x,begin)), last=minute(Math.max(mouse.x,begin))
                                        let n=Math.max(5,last-first+1)
                                        root.jump(n,Math.floor(Date.now()/60000)-last-Math.floor((n-last+first-1)/2),true)
                                    } else if (root.held) {
                                        root.held=false
                                        pick(mouse.x)
                                    } else {
                                        pick(mouse.x)
                                        root.held=root.cursor>=0
                                    }
                                }
                            }
                        }
                        Column {
                            anchors.centerIn: parent
                            spacing: 8
                            visible: !root.points.length
                            Label { anchors.horizontalCenter: parent.horizontalCenter; text: tr.t("empty"); font.bold: true; font.pixelSize: Style.font.heading }
                            Label { anchors.horizontalCenter: parent.horizontalCenter; text: tr.t(root.archiveError ? (root.activeUnit ? "unavailable" : "ready") : "archive"); color: root.faint }
                        }
                    }
                    RowLayout {
                        Label { text: root.dateAt(root.cutoff-root.span+1); color: root.faint }
                        Item { Layout.fillWidth: true }
                        Label { text: tr.t(root.held ? "held" : "hint"); color: root.faint; Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter }
                        Item { Layout.fillWidth: true }
                        Label { text: root.dateAt(root.cutoff); color: root.faint }
                    }
                    Label { text: tr.t("archive"); color: root.faint; Layout.fillWidth: true }
                }
                ColumnLayout {
                    visible: root.tab === 1 && !root.anomalyVisible
                    Layout.fillHeight: true
                    Layout.fillWidth: true
                    RowLayout {
                        Label { text: tr.t("evidence"); Layout.fillWidth: true; wrapMode: Text.WordWrap }
                        Chip {
                            objectName: "openCaptures"
                            text: tr.t("captures")
                            onClicked: { root.tab=10; capturePage.stopped=false; capturePage.refresh() }
                        }
                        Chip {
                            objectName: "openAnomalies"
                            text: tr.t("anomalies")
                            primary: true
                            onClicked: {
                                root.anomalyVisible=true
                                anomalyPage.details=false
                                anomalyPage.jump(Math.min(1440,root.span),root.offset)
                            }
                        }
                    }
                    Controls.ScrollView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Controls.TextArea {
                            id: reportText
                            objectName: "report"
                            readOnly: true
                            selectByMouse: true
                            textFormat: TextEdit.PlainText
                            text: root.summary || tr.t("unavailable")
                            color: root.ink
                            background: Rectangle { radius: 6; color: root.tile }
                            font.family: "monospace"
                            wrapMode: TextEdit.Wrap
                            padding: 12
                        }
                    }
                    RowLayout {
                        Chip { text: tr.t("copy"); enabled: !!root.summary; onClicked: { reportText.selectAll(); reportText.copy(); reportText.deselect(); root.note = "copied" } }
                        Chip { objectName: "openExport"; text: tr.t("export"); enabled: !!root.summary; onClicked: root.openExport(root.cutoff-root.span+1,root.cutoff) }
                        Chip { objectName: "reportReplay"; text: tr.t("replay"); enabled: root.incidentAt(reportText)>0; onClicked: root.replay(root.incidentAt(reportText),root.incidentKey(reportText),1) }
                        Label { Layout.fillWidth: true; text: tr.t("chooseIncident"); color: root.faint; wrapMode: Text.WordWrap }
                    }
                }
                Export {
                    id: exportPage
                    objectName: "exportPage"
                    viewer: root
                    strings: tr
                    visible: root.tab===9
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    onVisibleChanged: if (!visible) reset()
                    onBack: { root.tab=root.exportParent; root.refresh() }
                }
                Captures {
                    id: capturePage
                    objectName: "capturePage"
                    viewer: root
                    strings: tr
                    visible: root.tab===10
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    onBack: {root.tab=1;root.refresh()}
                    onInspect: stamp=>root.replay(stamp,"cpu",0)
                }
                Replay {
                    id: replayPage
                    objectName: "replayPage"
                    viewer: root
                    strings: tr
                    visible: root.tab===8
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    onBack: { root.tab=root.returnTab; root.refresh() }
                    onInspect: (key,minute)=>root.inspectAt(key,minute)
                }
                Anomalies {
                    id: anomalyPage
                    objectName: "anomalyPage"
                    viewer: root
                    strings: tr
                    visible: root.tab === 1 && root.anomalyVisible
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    onBack: { root.anomalyVisible=false; root.refresh() }
                    onInspect: (metric, minute) => {
                        root.anomalyVisible=false
                        root.inspectAt(metric,minute)
                    }
                }
                Boot {
                    id: bootPage
                    objectName: "bootPage"
                    viewer: root
                    strings: tr
                    visible: root.tab === 7
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                }
                Hardware {
                    id: hardwarePage
                    objectName: "hardwarePage"
                    viewer: root
                    strings: tr
                    visible: root.tab === 6
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                }
                Crashes {
                    id: crashPage
                    objectName: "crashPage"
                    viewer: root
                    strings: tr
                    visible: root.tab === 5
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                }
                ColumnLayout {
                    visible: root.tab === 4
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10
                    RowLayout {
                        Label { text: tr.t("desktop"); Layout.fillWidth: true }
                        Label { text: tr.t(root.desktopAlerts ? "on" : "off") }
                        Kit.ToggleSwitch {
                            objectName: "desktop"
                            checked: root.desktopAlerts
                            busy: !root.alertsReady || alertPolicy.running
                            onToggled: { root.desktopAlerts = !root.desktopAlerts; root.note = "" }
                        }
                    }
                    RowLayout {
                        Label { text: tr.t("holdTime"); Layout.fillWidth: true }
                        NumberBox { id: holdBox; objectName: "holdTime"; from: 1; to: 3600; value: 10 }
                    }
                    RowLayout {
                        Label { text: tr.t("cooldown"); Layout.fillWidth: true }
                        NumberBox { id: cooldownBox; from: 10; to: 86400; stepSize: 10; value: 300 }
                    }
                    RowLayout {
                        Chip {
                            objectName: "saveAlerts"
                            text: tr.t("saveAlerts")
                            primary: true
                            enabled: root.alertsReady && !alertPolicy.running
                            onClicked: {
                                root.note = ""
                                alertPolicy.command = [root.exe,"--alerts",root.desktopAlerts ? "on" : "off",
                                                       String(holdBox.value),String(cooldownBox.value)]
                                alertPolicy.running = true
                            }
                        }
                        Chip { text: tr.t("testAlert"); enabled: !testAlert.running; onClicked: testAlert.running = true }
                    }
                    Label { text: tr.t("alertHelp"); Layout.fillWidth: true; wrapMode: Text.WordWrap; color: root.faint }
                    RowLayout {
                        Label { text: tr.t("recentEvents"); font.bold: true; Layout.fillWidth: true }
                        Chip { objectName: "alertReplay"; text: tr.t("replay"); enabled: root.incidentAt(alertText)>0; onClicked: root.replay(root.incidentAt(alertText),root.incidentKey(alertText),1) }
                    }
                    Controls.ScrollView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Controls.TextArea {
                            id: alertText
                            readOnly: true
                            selectByMouse: true
                            textFormat: TextEdit.PlainText
                            text: root.events || tr.t("noEvents")
                            color: root.ink
                            background: Rectangle { radius: 6; color: root.tile }
                            font.family: "monospace"
                            wrapMode: TextEdit.Wrap
                            padding: 10
                        }
                    }
                }
                Activity {
                    id: ioPage
                    objectName: "ioPage"
                    viewer: root
                    strings: tr
                    visible: root.tab === 3 && root.ioVisible
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    onBack: { root.ioVisible=false; root.refresh() }
                }
                Explorer {
                    id: explorer
                    objectName: "explorer"
                    visible: root.tab === 3 && root.exploring
                    viewer: root
                    strings: tr
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    onBack: { root.exploring = false; root.refresh() }
                }
                ColumnLayout {
                    visible: root.tab === 3 && !root.exploring && !root.ioVisible
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 12
                    RowLayout {
                        Chip { text: tr.t("cpu"); chosen: !root.memoryRank; onClicked: root.memoryRank = false }
                        Chip { objectName: "rankRam"; text: tr.t("ram"); chosen: root.memoryRank; onClicked: root.memoryRank = true }
                        Item { Layout.fillWidth: true }
                        Chip { objectName: "openIo"; text: tr.t("io"); onClicked: { root.ioVisible=true; ioPage.start() } }
                        Chip { objectName: "openHistory"; text: tr.t("history"); primary: true; onClicked: root.showHistory("") }
                        Label { Layout.maximumWidth: 215; text: root.dateAt(root.firstMinute) + (root.firstMinute === root.lastMinute ? "" : " – " + root.dateAt(root.lastMinute)) }
                        Chip { text: tr.t("recent"); chosen: !root.held; onClicked: { root.held = false; root.cursor = -1; root.leaders = null; root.refresh() } }
                    }
                    Label {
                        text: root.frame ? tr.t("peak") + " · " + tr.t(root.memoryRank ? "ram" : "cpu") + " " + root.frame.score + "%  ·  " +
                            Qt.locale(I18n.formatLocale).toString(new Date(root.frame.stamp),"dd MMM  HH:mm:ss") : tr.t("noTasks")
                        font.bold: true
                        color: root.accent
                    }
                    Repeater {
                        model: [null].concat(root.frame ? root.frame.rows : [])
                        Rectangle {
                            id: taskLine
                            required property int index
                            required property var modelData
                            readonly property var row: modelData
                            Layout.fillWidth: true
                            implicitHeight: 38
                            radius: 6
                            color: row ? root.tile : "transparent"
                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: 9
                                Label { visible: !taskLine.row; Layout.fillWidth: true; text: tr.t("program") }
                                Controls.AbstractButton {
                                    objectName: "app"+taskLine.index
                                    visible: !!taskLine.row
                                    enabled: !!taskLine.row && taskLine.row.name !== "unknown"
                                    Layout.fillWidth: true
                                    hoverEnabled: true
                                    contentItem: Label {
                                        color: parent.enabled ? root.accent : root.faint
                                        font.underline: parent.hovered || parent.visualFocus
                                        text: taskLine.row ? taskLine.row.name + (parent.enabled ? "  ›" : "") : ""
                                    }
                                    onClicked: root.showHistory(taskLine.row.name)
                                }
                                Label { Layout.preferredWidth: 100; text: taskLine.row ? String(taskLine.row.pid) : "PID" }
                                Label { Layout.preferredWidth: 106; horizontalAlignment: Text.AlignRight; text: taskLine.row ? (taskLine.row.cpu_bp < 0 ? "—" : I18n.formatNumber(taskLine.row.cpu_bp/100,2)+"%") : tr.t("cpu") }
                                Label { Layout.preferredWidth: 144; horizontalAlignment: Text.AlignRight; text: taskLine.row ? I18n.formatNumber(taskLine.row.rss_kib/1024,1)+" MiB" : "RSS" }
                            }
                        }
                    }
                    Label { visible: !!root.frame && !root.frame.rows.length; text: tr.t("noActivity"); color: root.faint }
                    Item { Layout.fillHeight: true }
                    Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; text: tr.t(root.tracking ? "taskHint" : "taskOff"); color: root.faint }
                }
                ColumnLayout {
                    visible: root.tab === 2
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 14
                    RowLayout {
                        Label { text: tr.t("login"); Layout.fillWidth: true }
                        Label { text: tr.t(root.atLogin ? "on" : "off") }
                        Kit.ToggleSwitch { objectName: "login"; checked: root.atLogin; busy: change.running; onToggled: root.controlUnit(root.atLogin ? "disable" : "enable") }
                    }
                    RowLayout {
                        Label { text: tr.t("tracking"); Layout.fillWidth: true }
                        Label { text: tr.t(root.tracking ? "on" : "off") }
                        Kit.ToggleSwitch { objectName: "tracking"; checked: root.tracking; busy: monitor.running; onToggled: root.trackingMode(root.tracking ? "off" : "on") }
                    }
                    RowLayout {
                        Label { text: tr.t("interval"); Layout.fillWidth: true }
                        NumberBox { id: intervalBox; objectName: "interval"; from: 100; to: 60000; stepSize: 100; value: 1000 }
                    }
                    RowLayout {
                        Label { text: tr.t("days"); Layout.fillWidth: true }
                        NumberBox { id: daysBox; from: 1; to: 30; value: 7 }
                    }
                    RowLayout {
                        Label { text: tr.t("threshold"); Layout.fillWidth: true }
                        NumberBox { id: pctBox; from: 1; to: 100; value: 90 }
                    }
                    Label { text: tr.t("privacy"); color: root.faint; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                    Label { text: tr.t("sensors"); color: root.faint; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                    Chip { objectName: "save"; text: tr.t("save"); primary: true; enabled: root.loaded && !save.running; onClicked: save.running = true }
                    Item { Layout.fillHeight: true }
                }
            }
        }
    }
}
