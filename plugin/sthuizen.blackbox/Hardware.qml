import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons

ColumnLayout {
    id: page
    required property var viewer
    required property var strings
    property var live: null
    property var history: []
    property var clients: []
    property bool showClients: false
    property bool enabledTracking: false
    property int device: 0
    property int span: 60
    property string metric: heat && heat.fan_rpm >= 0 ? "fan_rpm" : "vram_bp"
    property bool historyError: false
    property bool clientError: false
    property int cursor: -1
    property int end: Math.floor(Date.now()/60000)
    readonly property int step: Math.ceil(span/240)
    readonly property int first: Math.floor((end-span+1)/step)*step
    readonly property int bins: Math.floor((end-first)/step)+1
    readonly property var gpu: live ? live.gpus[device] || null : null
    readonly property var bat: live ? live.battery : null
    readonly property var heat: live ? live.thermal : null
    readonly property var selected: cursor < 0 ? null : history.find(r=>r.minute === first+step*cursor)
    readonly property bool fans: metric === "fan_rpm"
    readonly property real heatMax: Math.max(100,...history.map(r=>Math.max(r.cpu_c,r.gpu_c)))
    readonly property bool temperature: metric === "cpu_c" || metric === "gpu_c"
    readonly property real scaleMax: fans ? Math.ceil(Math.max(1,...history.map(r=>r.fan_rpm))/1000)*1000 : temperature ? Math.max(100,...history.map(r=>r[metric])) : metric === "vram_bp" ? 10000 : metric === "health_bp" ? Math.max(10000,...history.map(r=>r.health_bp)) : 100
    spacing: 9
    function t(key) { return strings.t(key) }
    function fmt(n, unit, divisor, decimals) {
        return Number.isSafeInteger(n) && n >= 0 ? I18n.formatNumber(n/(divisor||1),decimals||0)+unit : "—"
    }
    function amount(used, total) {
        return fmt(used,"",1048576)+" / "+fmt(total," MiB",1048576)
    }
    function percent(used,total) {
        return used >= 0 && total > 0 ? Math.min(1,used/total) : 0
    }
    function reading(n) {
        return fans ? fmt(n," RPM") : temperature ? fmt(n,"°C") : (metric === "vram_bp" || metric === "health_bp") ? fmt(n,"%",100,1) : fmt(n,"%")
    }
    function flags() {
        if (!heat) return "—"
        let bits = 0, known = false
        for (let d of live.gpus) if (d.thermal_mask >= 0) { bits |= d.thermal_mask; known=true }
        if (bits) return ["CPU","GPU","SoC"].filter((s,i)=> bits & (1<<i)).join(" + ")
        return known ? t("noFlags") : t("noFlagsSensor")
    }
    function refresh() {
        if (showClients) { if (!drm.running) drm.running = true; return }
        if (!sensors.running) sensors.running = true
        if (archive.running) { archive.pending = true; return }
        end = Math.floor(Date.now()/60000)
        archive.command = [viewer.exe,"--hardware-history",String(span)]
        archive.running = true
    }
    function numeric(obj,fields) {
        return obj && fields.every(k=>Number.isSafeInteger(obj[k]) && obj[k]>=-1)
    }
    function valid(d) {
        let b = d.battery
        return Array.isArray(d.gpus) && d.gpus.length<=16 && d.gpus.every(g=>
            numeric(g,["busy","vram_used","vram_total","gtt_used","gtt_total","temp","thermal_mask"]) &&
            g.busy<=100 && g.thermal_mask<=7 && typeof g.card==="string" && /^card[0-9]{1,3}$/.test(g.card) &&
            typeof g.driver==="string" && /^[a-zA-Z0-9_.+-]{1,64}$/.test(g.driver)) &&
            numeric(d.thermal,["fan_rpm","cpu_c","cooling","package_count","core_count","cores"]) &&
            numeric(b,["charge_pct","health_bp","cycles","power_mw","remaining_min","full","design"]) &&
            b.charge_pct<=100 && ["uAh","uWh",""].includes(b.unit) &&
            ["Unknown","Charging","Discharging","Full","Not charging"].includes(b.state)
    }
    Process {
        id: sensors
        command: [page.viewer.exe,"--hardware"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    let d = JSON.parse(text.slice(0,12000))
                    if (!page.valid(d)) throw Error()
                    if (page.device >= d.gpus.length) page.device = 0
                    page.live = d
                } catch(e) { page.live = null }
            }
        }
        onExited: code => { if (code !== 0) page.live = null }
    }
    Process {
        id: archive
        property bool pending: false
        stdout: StdioCollector {
            onStreamFinished: {
                if (archive.pending) return
                try {
                    let rows = JSON.parse(text.slice(0,80000))
                    if (!Array.isArray(rows) || rows.length>241 || !rows.every(r=>
                        page.numeric(r,["fan_rpm","minute","gpu","vram_bp","gpu_c","cpu_c","cooling","throttled","charge","health_bp"]) &&
                        r.minute >= page.first-1 && r.minute <= page.end+1 && r.throttled<=1)) throw Error()
                    page.history = rows
                    page.historyError = false
                } catch(e) { page.history = []; page.historyError = true }
            }
        }
        onExited: code => {
            if (pending) { pending=false; Qt.callLater(()=>page.refresh()) }
            else if (code !== 0) { page.history = []; page.historyError = true }
        }
    }
    Process {
        id: drm
        command: [page.viewer.exe,"--gpu-processes"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    let d = JSON.parse(text.slice(0,10000))
                    if (typeof d.enabled !== "boolean" || !Array.isArray(d.rows) || d.rows.length>20 ||
                        !d.rows.every(r=>page.numeric(r,["pid","engine_bp","vram_kib"]) && r.pid>0 &&
                        typeof r.name==="string" && /^[A-Za-z0-9_.+-]{1,64}$/.test(r.name))) throw Error()
                    page.enabledTracking = d.enabled
                    page.clients = d.enabled ? d.rows : []
                    page.clientError = false
                } catch(e) { page.clientError = true; page.clients = [] }
            }
        }
        onExited: code => { if (code !== 0) { page.clientError=true; page.clients=[] } }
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
        implicitWidth: label.implicitWidth+18
        implicitHeight: 31
        hoverEnabled: true
        background: Rectangle {
            radius: 6
            border.width: action.chosen || action.visualFocus ? 1 : 0
            border.color: page.viewer.accent
            color: action.chosen || action.hovered ? Qt.tint(page.viewer.paper,Qt.alpha(page.viewer.accent,0.22)) : page.viewer.tile
        }
        contentItem: Caption { id: label; text: action.text; verticalAlignment: Text.AlignVCenter; horizontalAlignment: Text.AlignHCenter }
    }
    component Card: Rectangle {
        property string title
        property string value
        property string detail
        property string extra
        property real progress
        Layout.fillWidth: true
        Layout.preferredWidth: 215
        implicitHeight: 122
        color: page.viewer.tile
        radius: 7
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 10
            spacing: 3
            Caption { Layout.fillWidth: true; text: parent.parent.title; color: page.viewer.faint }
            Caption { Layout.fillWidth: true; text: parent.parent.value; font.bold: true; font.pixelSize: Style.font.heading }
            Rectangle {
                height: 4; radius: 2; color: page.viewer.tile; Layout.fillWidth: true
                Rectangle { height: 4; radius: 2; color: page.viewer.accent; width: parent.width*parent.parent.parent.progress }
            }
            Caption { Layout.fillWidth: true; text: parent.parent.detail }
            Caption { Layout.fillWidth: true; text: parent.parent.extra; color: page.viewer.faint }
        }
    }
    RowLayout {
        Action { text: page.t("overview"); chosen: !page.showClients; onClicked: { page.showClients=false; page.refresh() } }
        Action { objectName: "gpuClients"; text: page.t("gpuClients"); chosen: page.showClients; onClicked: { page.showClients=true; page.refresh() } }
        Item { Layout.fillWidth: true }
        Action {
            visible: !page.showClients && !!page.live && page.live.gpus.length>1
            text: page.gpu ? page.gpu.card+" ›" : ""
            onClicked: page.device=(page.device+1)%page.live.gpus.length
        }
        Caption { color: page.viewer.faint; text: page.showClients ? page.t("allGpus") : page.gpu ? page.gpu.driver+" · "+page.gpu.card : page.t("missingGpu") }
        Action { text: page.t("refresh"); onClicked: page.refresh() }
    }
    ColumnLayout {
        visible: !page.showClients
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 9
        RowLayout {
            spacing: 8
            Card {
                title: "GPU  ·  "+(page.gpu ? page.fmt(page.gpu.temp,"°C") : "—")
                value: page.gpu ? page.fmt(page.gpu.busy,"%") : "—"
                progress: page.gpu ? page.percent(page.gpu.busy,100) : 0
                detail: "CPU  "+(page.heat ? page.fmt(page.heat.cpu_c,"°C") : "—")
                extra: page.t("cooling")+"  "+(page.heat ? page.fmt(page.heat.cooling,"") : "—")
            }
            Card {
                title: "VRAM"
                value: progress>0 || (page.gpu && page.gpu.vram_total>0 && page.gpu.vram_used===0) ? page.fmt(Math.round(progress*1000),"%",10,1) : "—"
                progress: page.gpu ? page.percent(page.gpu.vram_used,page.gpu.vram_total) : 0
                detail: page.gpu ? page.amount(page.gpu.vram_used,page.gpu.vram_total) : "—"
                extra: "GTT  "+(page.gpu ? page.amount(page.gpu.gtt_used,page.gpu.gtt_total) : "—")
            }
            Card {
                title: page.t(width < 245 ? "battery" : "health")+" · "+(page.bat ? page.fmt(page.bat.cycles," "+page.t("cycles")) : "—")
                value: page.bat ? page.fmt(page.bat.health_bp,"%",100,2) : "—"
                progress: page.bat ? page.percent(page.bat.health_bp,10000) : 0
                detail: page.bat && page.bat.unit ? page.fmt(page.bat.full,"",1000,1)+" / "+page.fmt(page.bat.design,page.bat.unit==="uWh" ? " mWh" : " mAh",1000,1) : "—"
                extra: page.bat ? page.fmt(page.bat.charge_pct,"%")+" · "+page.bat.state : "—"
            }
        }
        RowLayout {
            Caption { text: page.t("fan_rpm")+"  "+page.fmt(page.heat ? page.heat.fan_rpm : -1," RPM"); color: page.viewer.accent }
            Caption { Layout.fillWidth: true; text: page.t("thermalFlags")+"  "+page.flags() }
            Caption { text: page.t("draw")+"  "+(page.bat ? page.fmt(page.bat.power_mw," W",1000,2) : "—") }
            Caption { visible: !!page.bat && page.bat.remaining_min>=0; text: page.bat ? "  ≈ "+page.fmt(page.bat.remaining_min," min") : "" }
        }
        RowLayout {
            spacing: 4
            Repeater {
                model: ["fan_rpm","vram_bp","gpu","gpu_c","cpu_c","charge","health_bp"]
                Action {
                    required property string modelData
                    text: page.t(modelData)
                    chosen: page.metric===modelData
                    onClicked: page.metric=modelData
                }
            }
            Item { Layout.fillWidth: true }
            Repeater {
                model: ["1h","24h","7d"]
                Action {
                    required property int index
                    required property string modelData
                    readonly property int duration: [60,1440,10080][index]
                    text: modelData
                    chosen: page.span===duration
                    onClicked: { page.span=duration; page.history=[]; page.refresh() }
                }
            }
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: page.viewer.tile
            radius: 6
            Canvas {
                id: graph
                anchors.fill: parent
                anchors.margins: 8
                readonly property var sourceData: [page.metric,page.history,page.first,page.bins,page.viewer.accent,page.viewer.ink,Commons.Color.urgent,page.scaleMax,page.heatMax]
                onSourceDataChanged: requestPaint()
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                onPaint: {
                    let c=getContext("2d")
                    c.reset()
                    let dx=width/page.bins
                    for (let row of page.history) {
                        let x=(row.minute-page.first)/page.step*dx
                        let n=row[page.metric]
                        if (n>=0) {
                            c.fillStyle=page.fans ? Qt.alpha(page.viewer.accent,0.5) : page.viewer.accent
                            let h=Math.max(1,height*n/page.scaleMax)
                            c.fillRect(x,height-h,Math.max(1,dx*0.82),h)
                        }
                        if (row.throttled===1) { c.fillStyle=Commons.Color.urgent; c.fillRect(x,0,Math.max(dx,2),6) }
                    }
                    if (!page.fans || !page.history.some(r=>r.fan_rpm>=0)) return
                    for (let key of ["cpu_c","gpu_c"]) {
                        c.strokeStyle=key==="cpu_c" ? page.viewer.ink : Commons.Color.urgent
                        c.lineWidth=2
                        c.beginPath()
                        let previous=-2
                        for (let row of page.history) {
                            if (row[key]<0) continue
                            let bin=(row.minute-page.first)/page.step
                            let x=(bin+0.5)*dx
                            let y=height-1-(height-2)*row[key]/page.heatMax
                            if (bin===previous+1) c.lineTo(x,y)
                            else { c.moveTo(x-1,y); c.lineTo(x+1,y) }
                            previous=bin
                        }
                        c.stroke()
                    }
                }
                Rectangle {
                    visible: page.cursor>=0
                    height: parent.height; width: parent.width/page.bins
                    x: page.cursor*width; color: Qt.alpha(page.viewer.ink,0.2)
                }
                MouseArea {
                    anchors.fill: parent; hoverEnabled: true
                    onPositionChanged: mouse => page.cursor=Math.max(0,Math.min(page.bins-1,Math.floor(mouse.x/width*page.bins)))
                    onExited: page.cursor=-1
                }
            }
            Caption {
                anchors.centerIn: parent
                visible: !page.history.some(r=>r[page.metric]>=0)
                text: page.t(page.historyError ? "historyError" : archive.running ? "loading" : "noHardware")
            }
        }
        RowLayout {
            Caption { text: page.viewer.dateAt(page.first); color: page.viewer.faint }
            Item { Layout.fillWidth: true }
            Caption {
                text: page.cursor<0 ? page.t("scale")+" "+page.reading(page.scaleMax) :
                    page.viewer.dateAt(page.first+page.cursor*page.step)+" · "+page.reading(page.selected ? page.selected[page.metric] : -1)
            }
            Caption {
                visible: page.fans
                text: "CPU "+(page.cursor<0 ? "°C" : page.fmt(page.selected ? page.selected.cpu_c : -1,"°C"))
            }
            Caption {
                visible: page.fans
                color: Commons.Color.urgent
                text: "GPU "+(page.cursor<0 ? "°C" : page.fmt(page.selected ? page.selected.gpu_c : -1,"°C"))
            }
            Caption { visible: page.fans && page.cursor<0; text: "0–"+page.heatMax+"°C" }
            Item { Layout.fillWidth: true }
            Caption { text: page.viewer.dateAt(page.end); color: page.viewer.faint }
        }
        Caption {
            Layout.fillWidth: true; wrapMode: Text.WordWrap; color: page.viewer.faint
            text: page.t("throttle")+"  "+page.t(page.history.some(r=>r.throttled===1) ? "foundThrottle" :
                page.history.some(r=>r.throttled===0) ? "noThrottle" : "noThrottleSensor")+"  "+page.t("thermalNote")
        }
    }
    ColumnLayout {
        visible: page.showClients
        Layout.fillHeight: true
        Layout.fillWidth: true
        RowLayout {
            Caption { Layout.fillWidth: true; text: page.t("program") }
            Caption { Layout.preferredWidth: 100; text: "PID" }
            Caption { Layout.preferredWidth: 120; text: page.t("engines") }
            Caption { Layout.preferredWidth: 130; text: "VRAM" }
        }
        Caption {
            visible: !page.clients.length
            text: page.t(drm.running ? "loading" : page.clientError ? "historyError" : !page.enabledTracking ? "taskOff" : "noClients")
            Layout.fillWidth: true; wrapMode: Text.WordWrap
        }
        ListView {
            Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 4
            model: page.clients
            delegate: Rectangle {
                required property var modelData
                width: ListView.view.width; height: 35; color: page.viewer.tile; radius: 5
                RowLayout {
                    anchors.fill: parent
                    Caption { Layout.fillWidth: true; Layout.leftMargin: 8; text: modelData.name }
                    Caption { Layout.preferredWidth: 100; text: String(modelData.pid) }
                    Caption { Layout.preferredWidth: 120; text: page.fmt(modelData.engine_bp,"%",100,2) }
                    Caption { Layout.preferredWidth: 130; text: page.fmt(modelData.vram_kib," MiB",1024,1) }
                }
            }
        }
        Caption { Layout.fillWidth: true; wrapMode: Text.WordWrap; text: page.t("engineHint"); color: page.viewer.faint }
    }
}
