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
    signal back()
    signal inspect(string metric, int minute)
    property var dataSet: null
    property bool failed: false
    property bool playing: false
    property int position: 0
    property int radius: 10
    property int speed: 1
    property real source: 0
    readonly property bool seconds: bucket===0
    function labelTime(value) {
        return seconds ? Qt.locale(I18n.formatLocale).toString(new Date(value*1000),"dd MMM  HH:mm:ss") : viewer.dateAt(value)
    }
    function normalize(d) {
        if (!d || d.focus!==source || !Number.isSafeInteger(d.last) || d.last<source || d.last>source+60 ||
            !Array.isArray(d.samples) || d.samples.length>121) throw Error()
        let first=source-60, frames=Array(d.last-first+1).fill(null)
        for (let r of d.samples) {
            if (!r || !Number.isSafeInteger(r.second) || r.second<first || r.second>d.last || frames[r.second-first] ||
                !viewer.fields.every(k=>Number.isSafeInteger(r[k]) && r[k]>=-1)) throw Error()
            frames[r.second-first]=r
        }
        return {first:first,last:d.last,focus:source,frames:frames,recorded:d.samples.length,markers:d.manual ? [] : [source]}
    }
    property int bucket: 1
    property string metric: "cpu"
    readonly property int count: dataSet ? dataSet.frames.length : 0
    readonly property real minute: dataSet ? dataSet.first+position : 0
    readonly property var frame: dataSet?.frames[position] || null
    readonly property int focusIndex: dataSet ? dataSet.focus-dataSet.first : 0
    readonly property bool marked: !!dataSet?.markers.includes(minute)
    spacing: 9
    function t(k) { return strings.t(k) }
    function start(at,key,width) {
        source=at
        metric=key
        bucket=width
        speed=1
        load(10)
    }
    function load(size) {
        playing=false
        radius=size
        failed=false
        dataSet=null
        position=0
        if (request.running) { request.pending=true; return }
        request.command=seconds ? [viewer.exe,"--capture",String(source)] : [viewer.exe,"--replay",String(source),String(radius),metric,String(bucket)]
        request.running=true
    }
    function seek(i) {
        playing=false
        position=Math.max(0,Math.min(count-1,Math.round(i)))
    }
    function toggle() {
        if (count<2 || !dataSet.recorded) return
        if (position===count-1) position=0
        playing=!playing
    }
    function valid(d) {
        let n=x=>Number.isSafeInteger(x) && x>0 && x<100000000
        return d && n(d.first) && n(d.focus) && n(d.last) && d.focus>=source && d.focus<source+bucket &&
            d.first<=d.focus && d.focus<=d.last && d.focus-d.first<=radius && d.last-d.focus<=radius &&
            Array.isArray(d.frames) && d.frames.length===d.last-d.first+1 &&
            d.frames.every((p,i)=>p===null || (p && p.minute===d.first+i &&
                viewer.fields.every(k=>Number.isSafeInteger(p[k]) && p[k]>=-1))) &&
            d.frames.filter(p=>p!==null).length===d.recorded && Array.isArray(d.markers) &&
            d.markers.length<=d.frames.length && d.markers.every(m=>n(m) && m>=d.first && m<=d.last)
    }
    onVisibleChanged: if (!visible) playing=false
    Timer {
        interval: 1000/page.speed
        running: page.playing && page.visible
        repeat: true
        onTriggered: {
            if (page.position<page.count-1) page.position++
            if (page.position>=page.count-1) page.playing=false
        }
    }
    Process {
        id: request
        property bool pending: false
        stdout: StdioCollector {
            onStreamFinished: {
                if (request.pending) return
                try {
                    let d=JSON.parse(text.slice(0,120000))
                    if (page.seconds) d=page.normalize(d)
                    else if (!page.valid(d)) throw Error()
                    page.dataSet=d
                    page.position=Math.max(0,page.focusIndex-5)
                    page.source=d.focus
                    if (!page.seconds) page.bucket=1
                } catch(e) { page.failed=true }
            }
        }
        onExited: code=>{
            if (pending) { pending=false; Qt.callLater(()=>page.load(page.radius)) }
            else if (code!==0) page.failed=true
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
        Action { objectName: "replayBack"; text: "‹ "+page.t("backReplay"); onClicked: page.back() }
        Caption { text: page.t("replay"); font.bold: true; font.pixelSize: Style.font.heading }
        Item { Layout.fillWidth: true }
        Caption { text: page.t(page.seconds ? "secondMode" : "contextMinutes"); color: page.viewer.faint }
        Action { visible: page.seconds; text: page.t("refresh"); enabled: !request.running; onClicked: page.load(10) }
        Repeater {
            model: page.seconds ? [] : [5,10,30,60,120]
            Action {
                required property int modelData
                objectName: "radius"+modelData
                text: "±"+modelData
                chosen: page.radius===modelData
                enabled: !request.running
                onClicked: page.load(modelData)
            }
        }
    }
    RowLayout {
        Caption { text: page.dataSet ? page.labelTime(page.minute) : ""; font.bold: true }
        Caption {
            color: page.marked ? Commons.Color.urgent : page.viewer.accent
            text: !page.dataSet ? "" : !page.frame ? page.t("minuteGap") : page.marked ? page.t("incidentMarker") :
                page.t(page.seconds ? "relativeSeconds" : "relativeTime").arg((page.position>page.focusIndex ? "+" : "")+(page.position-page.focusIndex))
        }
        Item { Layout.fillWidth: true }
        Action {
            objectName: "replayFocus"
            text: page.dataSet ? page.t("focusTime").arg(page.labelTime(page.dataSet.focus)) : page.t("loading")
            enabled: !!page.dataSet
            onClicked: page.seek(page.focusIndex)
        }
    }
    Item {
        Layout.fillHeight: true
        Layout.fillWidth: true
        ColumnLayout {
            anchors.fill: parent
            visible: !!page.dataSet && page.dataSet.recorded>0
            spacing: 4
            Repeater {
                model: page.viewer.fields
                Rectangle {
                    id: strip
                    required property string modelData
                    readonly property real high: ["cpu","ram","gpu"].includes(modelData) ? 100 :
                        (page.dataSet?.frames.reduce((v,r)=>Math.max(v,r ? r[modelData] : -1),1) || 1)
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 32
                    color: page.viewer.tile
                    radius: 5
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        Caption {
                            Layout.preferredWidth: 92
                            text: page.t(strip.modelData)
                            font.bold: strip.modelData===page.metric
                            color: strip.modelData===page.metric ? page.viewer.accent : page.viewer.ink
                        }
                        Item {
                            id: plot
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            readonly property real unit: width/Math.max(1,page.count)
                            Canvas {
                                id: bars
                                anchors.fill: parent
                                Connections {
                                    target: page
                                    function onDataSetChanged() { bars.requestPaint() }
                                }
                                Connections {
                                    target: page.viewer
                                    function onAccentChanged() { bars.requestPaint() }
                                }
                                onPaint: {
                                    let c=getContext("2d")
                                    c.reset()
                                    let d=page.dataSet
                                    if (!d) return
                                    c.fillStyle=Qt.alpha(page.viewer.accent,0.8)
                                    d.frames.forEach((r,i)=>{
                                        if (!r || r[strip.modelData]<0) return
                                        let h=Math.max(2,(height-4)*r[strip.modelData]/strip.high)
                                        c.fillRect(i*plot.unit,height-2-h,Math.max(1,plot.unit-1),h)
                                    })
                                    c.fillStyle=Qt.tint(Commons.Color.urgent,Qt.alpha(page.viewer.ink,0.28))
                                    for (let m of d.markers) c.fillRect((m-d.first+0.5)*plot.unit-4,0,8,5)
                                }
                            }
                            Rectangle { x: (page.focusIndex+0.5)*plot.unit-1; width: 2; height: parent.height; color: page.viewer.faint }
                            Rectangle { x: (page.position+0.5)*plot.unit-1; width: 2; height: parent.height; color: page.viewer.ink }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onPressed: mouse=>page.seek(Math.floor(mouse.x/plot.unit))
                                onPositionChanged: mouse=>{ if (pressed) page.seek(Math.floor(mouse.x/plot.unit)) }
                            }
                        }
                        Caption {
                            Layout.preferredWidth: 110
                            horizontalAlignment: Text.AlignRight
                            text: page.frame ? page.viewer.fmt(strip.modelData,page.frame[strip.modelData]) : "—"
                        }
                    }
                }
            }
        }
        Caption {
            anchors.centerIn: parent
            visible: !page.dataSet?.recorded
            text: page.t(page.failed ? "unavailable" : request.running ? "loading" : "empty")
        }
    }
    RowLayout {
        Caption { text: page.dataSet ? page.labelTime(page.dataSet.first) : "" }
        Controls.Slider {
            id: scrub
            objectName: "replaySeek"
            Layout.fillWidth: true
            enabled: page.count>1
            from: 0
            to: Math.max(1,page.count-1)
            stepSize: 1
            value: page.position
            onPressedChanged: if (pressed) page.playing=false
            onMoved: page.seek(value)
            background: Rectangle {
                x: scrub.leftPadding
                y: scrub.topPadding+scrub.availableHeight/2-2
                width: scrub.availableWidth
                height: 4
                color: page.viewer.tile
                Rectangle { width: scrub.visualPosition*parent.width; height: 4; color: page.viewer.accent }
            }
            handle: Rectangle {
                x: scrub.leftPadding+scrub.visualPosition*(scrub.availableWidth-width)
                y: scrub.topPadding+(scrub.availableHeight-height)/2
                implicitWidth: 14
                implicitHeight: 14
                radius: 7
                color: page.viewer.ink
            }
        }
        Caption { text: page.dataSet ? page.labelTime(page.dataSet.last) : "" }
    }
    RowLayout {
        Action { objectName: "replayPrev"; text: "‹"; Accessible.name: page.t("previous"); enabled: page.position>0; onClicked: page.seek(page.position-1) }
        Action {
            objectName: "replayPlay"
            chosen: page.playing
            enabled: page.count>1 && !!page.dataSet?.recorded
            text: page.t(page.playing ? "pauseReplay" : "playReplay")
            onClicked: page.toggle()
        }
        Action { objectName: "replayNext"; text: "›"; Accessible.name: page.t("next"); enabled: page.position<page.count-1; onClicked: page.seek(page.position+1) }
        Item { Layout.fillWidth: true }
        Repeater {
            model: [1,2,4]
            Action {
                required property int modelData
                objectName: "rate"+modelData
                text: modelData+"×"
                chosen: page.speed===modelData
                onClicked: page.speed=modelData
            }
        }
        Item { Layout.fillWidth: true }
        Action { objectName: "replayExport"; visible: !page.seconds; text: page.t("export"); enabled: !!page.dataSet?.recorded; onClicked: page.viewer.openExport(page.dataSet.first,page.dataSet.last) }
        Action { objectName: "replayInspect"; text: page.t("inspectReplay"); enabled: !!page.frame; onClicked: page.inspect(page.metric,page.seconds ? Math.floor(page.minute/60) : page.minute) }
    }
    Caption {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        color: page.viewer.faint
        text: page.t(page.seconds ? "secondHint" : "replayHint")
    }
}
