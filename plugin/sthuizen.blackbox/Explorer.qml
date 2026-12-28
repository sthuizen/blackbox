import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import Quickshell.Io
import qs.Commons

ColumnLayout {
    id: view
    required property var viewer
    required property var strings
    signal back()
    property int span: 60
    property int offset: 0
    property string primary: ""
    property string comparison: ""
    property var dataSet: null
    property int cursor: -1
    property bool failed: false
    readonly property var names: dataSet ? dataSet.apps.map(a => a.name) : []
    readonly property var choices: names.filter(n => n !== primary)
    readonly property var appA: lookup(primary)
    readonly property var appB: lookup(comparison)
    readonly property bool ram: viewer.memoryRank
    readonly property string key: ram ? "rss_kib" : "cpu_bp"
    readonly property int bins: dataSet ? Math.ceil((dataSet.last-dataSet.first+1)/dataSet.step) : 1
    readonly property real high: Math.max(1,appA ? appA[key] : 0,appB ? appB[key] : 0)
    readonly property color second: viewer.ink
    spacing: 10
    function lookup(name) {
        return dataSet && name ? dataSet.apps.find(a => a.name === name) || null : null
    }
    function start(name, end) {
        primary = name
        comparison = ""
        span = 60
        offset = Math.min(10080-span,Math.max(0,Math.floor(Date.now()/60000)-end))
        refresh(true)
    }
    function refresh(clear) {
        if (clear) { dataSet = null; cursor = -1 }
        if (query.running) { query.pending = true; return }
        let args = [viewer.exe,"--explore",String(span),String(offset)]
        if (primary) args.push(primary)
        if (primary && comparison) args.push(comparison)
        query.command = args
        query.running = true
    }
    function valid(d) {
        let int = Number.isSafeInteger
        return d && int(d.first) && int(d.last) && d.first > 0 && d.last < 100000000 &&
            d.last-d.first+1 === span && d.step === Math.ceil(span/180) &&
            Array.isArray(d.apps) && d.apps.length <= 24 && d.apps.every(a =>
                a && typeof a.name === "string" && /^[A-Za-z0-9._+-]{1,64}$/.test(a.name) &&
                int(a.seen) && a.seen > 0 && a.seen <= span && validValues(a) &&
                Array.isArray(a.points) && a.points.length <= 180 && a.points.every(p =>
                    validValues(p) && int(p.minute) && p.minute >= d.first && p.minute <= d.last &&
                    (p.minute-d.first)%d.step === 0 && validTime(p.rss_minute,p.minute,d) &&
                    (p.cpu_bp === -1 ? p.cpu_minute === -1 : validTime(p.cpu_minute,p.minute,d))))
    }
    function validValues(p) {
        return p && Number.isSafeInteger(p.cpu_bp) && p.cpu_bp >= -1 && p.cpu_bp <= 10000 &&
            Number.isSafeInteger(p.rss_kib) && p.rss_kib >= 0
    }
    function validTime(m,b,d) {
        return Number.isSafeInteger(m) && m >= b && m < b+d.step && m <= d.last
    }
    function format(n) {
        if (n < 0) return "—"
        return ram ? I18n.formatNumber(n/1024,1)+" MiB" : I18n.formatNumber(n/100,2)+"%"
    }
    function value(app) {
        if (!app || !dataSet) return "—"
        if (cursor < 0) return strings.t("peak")+" "+format(app[key])
        let p = app.points.find(p => p.minute === dataSet.first+cursor*dataSet.step)
        if (!p || p[key] < 0) return "—"
        return format(p[key])+" · "+viewer.dateAt(ram ? p.rss_minute : p.cpu_minute)
    }
    Process {
        id: query
        property bool pending: false
        stdout: StdioCollector {
            onStreamFinished: {
                if (query.pending) return
                try {
                    if (text.length > 600000) throw Error()
                    let result = JSON.parse(text)
                    if (!view.valid(result)) throw Error()
                    view.dataSet = result
                    if (!view.primary && result.apps.length) view.primary = result.apps[0].name
                    view.failed = false
                } catch(e) { view.failed = true; view.dataSet = null }
            }
        }
        onExited: code => {
            if (pending) { pending = false; Qt.callLater(() => view.refresh(false)) }
            else if (code !== 0) { view.failed = true; view.dataSet = null }
        }
    }
    component Caption: Text {
        textFormat: Text.PlainText
        color: view.viewer.ink
        font.family: Style.font.family
        font.pixelSize: Style.font.subtitle
        elide: Text.ElideRight
    }
    component Action: Controls.AbstractButton {
        id: action
        property bool chosen: false
        implicitWidth: title.implicitWidth + 22
        implicitHeight: 33
        opacity: enabled ? 1 : 0.4
        hoverEnabled: true
        background: Rectangle {
            radius: 6
            color: action.hovered || action.chosen ? Qt.tint(view.viewer.paper,Qt.alpha(view.viewer.accent,0.22)) : view.viewer.tile
            border.color: view.viewer.accent
            border.width: action.chosen || action.visualFocus ? 1 : 0
        }
        contentItem: Caption { id: title; text: action.text; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
    }
    RowLayout {
        Action { objectName: "goBack"; text: "‹ "+view.strings.t("processes"); onClicked: view.back() }
        Item { Layout.fillWidth: true }
        Repeater {
            model: ["1h","6h","24h","7d"]
            Action {
                required property int index
                required property string modelData
                text: modelData
                objectName: "history"+modelData
                chosen: view.span === view.viewer.windows[index]
                onClicked: {
                    view.span = view.viewer.windows[index]
                    view.offset = Math.min(view.offset,10080-view.span)
                    view.refresh(true)
                }
            }
        }
        Action { text: "‹"; Accessible.name: view.strings.t("previous"); enabled: view.offset+view.span < 10080; onClicked: { view.offset = Math.min(10080-view.span,view.offset+view.span); view.refresh(true) } }
        Action { text: "›"; Accessible.name: view.strings.t("next"); enabled: view.offset > 0; onClicked: { view.offset = Math.max(0,view.offset-view.span); view.refresh(true) } }
        Action { text: view.strings.t("now"); onClicked: { view.offset = 0; view.refresh(true) } }
    }
    RowLayout {
        spacing: 8
        Action { text: view.strings.t("cpu"); chosen: !view.ram; onClicked: view.viewer.memoryRank = false }
        Action { text: "RSS"; chosen: view.ram; onClicked: view.viewer.memoryRank = true }
        Item { Layout.fillWidth: true }
        Caption { text: view.dataSet ? view.viewer.dateAt(view.dataSet.first)+"   –   "+view.viewer.dateAt(view.dataSet.last) : ""; color: view.viewer.faint }
    }
    RowLayout {
        spacing: 14
        Repeater {
            model: 2
            ColumnLayout {
                id: series
                required property int index
                readonly property bool compare: index === 1
                readonly property var app: compare ? view.appB : view.appA
                readonly property string name: compare ? view.comparison : view.primary
                readonly property color tint: compare ? view.second : view.viewer.accent
                Layout.fillWidth: true
                Layout.preferredWidth: 300
                RowLayout {
                    Rectangle { width: 10; height: 10; radius: 2; color: series.tint }
                    Controls.ComboBox {
                        id: menu
                        objectName: series.compare ? "compareApp" : "pickApp"
                        Layout.fillWidth: true
                        Layout.preferredWidth: 200
                        implicitHeight: 36
                        model: series.compare ? [view.strings.t("compare")].concat(view.choices) : view.names
                        currentIndex: series.name ? model.indexOf(series.name) : (series.compare ? 0 : -1)
                        enabled: view.names.length > 0
                        palette.window: view.viewer.paper
                        palette.base: view.viewer.paper
                        palette.text: view.viewer.ink
                        palette.windowText: view.viewer.ink
                        palette.buttonText: view.viewer.ink
                        palette.highlight: view.viewer.accent
                        palette.highlightedText: view.viewer.paper
                        background: Rectangle { color: view.viewer.tile; radius: 6; border.width: menu.activeFocus ? 1 : 0; border.color: series.tint }
                        contentItem: Caption {
                            leftPadding: 10
                            text: series.name || view.strings.t(series.compare ? "compare" : "program")
                            verticalAlignment: Text.AlignVCenter
                            color: series.tint
                            font.bold: true
                        }
                        onActivated: i => {
                            if (series.compare) view.comparison = i ? view.choices[i-1] : ""
                            else {
                                view.primary = view.names[i]
                                if (view.comparison === view.primary) view.comparison = ""
                            }
                        }
                    }
                }
                RowLayout {
                    Caption { Layout.fillWidth: true; text: view.value(series.app); color: series.tint }
                    Caption { text: series.app ? series.app.seen+" / "+view.span+" min" : ""; color: view.viewer.faint }
                }
            }
        }
    }
    Rectangle {
        Layout.fillWidth: true
        Layout.fillHeight: true
        color: view.viewer.tile
        radius: 6
        Canvas {
            id: graph
            anchors.fill: parent
            anchors.margins: 10
            readonly property var selected: [view.appA,view.appB,view.key,view.high,view.viewer.accent,view.second,view.bins]
            onSelectedChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: {
                let ctx = getContext("2d")
                ctx.reset()
                if (!view.dataSet) return
                let dx = width/view.bins
                ctx.fillStyle = view.viewer.tile
                for (let i=1; i<=4; ++i) ctx.fillRect(0,Math.floor((height-1)*i/4),width,1)
                let w = dx/(view.comparison ? 2 : 1)
                for (let i=0;i<2;++i) {
                    let app = i ? view.appB : view.appA
                    if (!app) continue
                    ctx.fillStyle = i ? view.second : view.viewer.accent
                    for (let p of app.points) {
                        if (p[view.key] < 0) continue
                        let x = (p.minute-view.dataSet.first)/view.dataSet.step*dx + i*w
                        let h = Math.max(1,(height-2)*p[view.key]/view.high)
                        ctx.fillRect(x,height-h,Math.max(1,w*0.85),h)
                    }
                }
            }
            Rectangle {
                visible: view.cursor >= 0
                width: parent.width/view.bins
                height: parent.height
                x: width*view.cursor
                color: Qt.alpha(view.viewer.ink,0.15)
            }
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                onPositionChanged: mouse => view.cursor = Math.min(view.bins-1,Math.max(0,Math.floor(mouse.x/width*view.bins)))
                onExited: view.cursor = -1
            }
        }
        Caption {
            anchors.centerIn: parent
            visible: !view.appA && !view.appB
            text: view.strings.t(view.failed ? "historyError" : query.running ? "loading" : "noHistory")
        }
    }
    RowLayout {
        Caption { text: view.strings.t("scale")+" "+view.format(view.high); color: view.viewer.faint }
        Item { Layout.fillWidth: true }
        Caption { text: view.dataSet ? (view.cursor < 0 ? view.dataSet.step+" min · "+view.strings.t("perBar") : view.viewer.dateAt(view.dataSet.first+view.cursor*view.dataSet.step)) : ""; color: view.viewer.faint }
    }
    Caption { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: view.viewer.faint; text: view.strings.t("historyHint") }
}
