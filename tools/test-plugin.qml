import QtQuick
import QtTest
import Quickshell
import qs.Commons

ShellRoot {
    id: test
    TestCase { id: driver; when: false }
    property var panel
    property var frame
    property int step: 0
    property int retries: 0
    function find(item, name) {
        if (item.objectName === name) return item
        for (let child of item.children) {
            let found = find(child, name)
            if (found) return found
        }
        return null
    }
    function ready(ok) {
        if (ok) { retries = 0; step++; return true }
        if (++retries > 18) { console.log("TEST FAILED",step); Qt.quit() }
        return false
    }
    Component.onCompleted: {
        let base = Quickshell.env("BB_ROOT")
        let c = Qt.createComponent("file://" + base + "/plugin/sthuizen.blackbox/Viewer.qml")
        if (c.status !== Component.Ready) { console.log("TEST FAILED",c.errorString()); Qt.quit(); return }
        panel = c.createObject(test, {exe:base+"/blackbox", systemctl:Quickshell.env("BB_TEMP")+"/systemctl"})
        panel.open("{}")
        frame = panel.data.find(c=>c.title === "Blackbox").contentItem
    }
    Timer {
        running: true
        repeat: true
        interval: 150
        onTriggered: {
            if (!test.panel) { Qt.quit(); return }
            let p=test.panel
            let button=name=>test.find(test.frame,name)
            switch(test.step) {
                case 0:
                    if (test.ready(p.loaded && p.points.length > 0)) button("run").clicked()
                    break
                case 1:
                    if (test.ready(p.activeUnit)) button("incidents").clicked()
                    break
                case 2:
                    if (test.ready(p.summary.includes("flagged minutes") && button("report").textFormat===TextEdit.PlainText)) button("settings").clicked()
                    break
                case 3:
                    if (test.ready(p.tab===2)) button("login").toggled()
                    break
                case 4:
                    if (test.ready(p.atLogin)) {
                        button("interval").value=1500
                        button("save").clicked()
                    }
                    break
                case 5:
                    if (test.ready(p.note==="saved")) button("login").toggled()
                    break
                case 6:
                    if (test.ready(!p.atLogin)) button("run").clicked()
                    break
                case 7:
                    if (test.ready(!p.activeUnit && p.tracking)) button("tracking").toggled()
                    break
                case 8:
                    if (test.ready(!p.tracking)) { button("timeline").clicked(); p.held=true; button("processes").clicked(); button("rankRam").clicked() }
                    break
                case 9:
                    if (test.ready(p.frame && p.frame.rows.length && p.held && p.memoryRank)) {
                        button("app1").clicked()
                    }
                    break
                case 10:
                    if (test.ready(button("explorer").names.length >= 2 && button("explorer").primary === p.frame.rows[0].name)) {
                        button("compareApp").activated(1)
                        button("history6h").clicked()
                    }
                    break
                case 11:
                    if (test.ready(button("explorer").appB && button("explorer").appA && button("explorer").span===360)) {
                        button("goBack").clicked()
                        button("alerts").clicked()
                    }
                    break
                case 12:
                    if (test.ready(p.alertsReady && p.tab===4 && !p.desktopAlerts)) {
                        button("desktop").toggled()
                        button("holdTime").value=17
                        button("saveAlerts").clicked()
                    }
                    break
                case 13:
                    if (test.ready(p.desktopAlerts && p.note==="saved")) {
                        button("crashPage").agent=Quickshell.env("BB_TEMP")+"/mock-agent"
                        button("crashes").clicked()
                    }
                    break
                case 14:
                    if (test.ready(button("crashPage").preview.includes("PID 420"))) button("askAgent").clicked()
                    break
                case 15:
                    if (test.ready(button("crashPage").confirm && !button("crashPage").feedback)) button("askAgent").clicked()
                    break
                case 16:
                    if (test.ready(button("crashPage").feedback==="agentOpened")) {
                        button("hardware").clicked()
                    }
                    break
                case 17:
                    let hw=button("hardwarePage")
                    if (!hw.live || !hw.history.length) { test.ready(false); break }
                    hw.metric="fan_rpm"
                    hw.cursor=hw.history[0].minute-hw.first
                    if (test.ready(hw.fans && hw.selected && hw.scaleMax>=hw.selected.fan_rpm &&
                                   hw.reading(0).endsWith(" RPM") && hw.reading(-1)==="—" &&
                                   hw.heatMax>=Math.max(hw.selected.cpu_c,hw.selected.gpu_c)))
                        button("gpuClients").clicked()
                    break
                case 18:
                    if (test.ready(button("hardwarePage").showClients && !button("hardwarePage").enabledTracking)) {
                        button("processes").clicked()
                        button("openIo").clicked()
                        button("ioSpan60").clicked()
                    }
                    break
                case 19:
                    if (test.ready(button("ioPage").frame && button("ioPage").span===60)) button("ioTcp").clicked()
                    break
                case 20:
                    if (test.ready(button("ioPage").tcp)) {
                        button("ioBack").clicked()
                        button("boot").clicked()
                    }
                    break
                case 21:
                    if (test.ready(button("bootPage").rows.length===1 && button("bootPage").issues.length===1)) {
                        button("bootAll").clicked()
                        button("bootFilter").text="SKIP"
                        if (button("bootPage").rows.length!==1 || button("bootPage").rows[0].name!=="skip.service") console.log("TEST FAILED filter")
                        button("bootHistory").clicked()
                    }
                    break
                case 22:
                    if (test.ready(button("bootPage").rows[0]?.at===1700000000)) button("bootUser").clicked()
                    break
                case 23:
                    if (test.ready(button("bootPage").snapshot?.user && button("bootPage").rows[0]?.activation_us===400000)) {
                        p.span=60; p.offset=0
                        button("incidents").clicked()
                        button("openAnomalies").clicked()
                    }
                    break
                case 24:
                    if (test.ready(button("anomalyPage").report?.total===1)) button("anomalyStats").clicked()
                    break
                case 25:
                    if (test.ready(button("anomalyPage").rows.length===9)) button("anomalyEvents").clicked()
                    break
                case 26:
                    if (test.ready(button("anomalyPage").rows.length===1)) {
                        button("anomalyRow").clicked()
                    }
                    break
                case 27:
                    if (test.ready(p.held && p.point?.cpu===95 && p.tab===0)) {
                        button("zoomIn").clicked()
                    }
                    break
                case 28:
                    if (test.ready(p.held && p.span===30 && p.point?.cpu===95)) button("openReplay").clicked()
                    break
                case 29:
                    if (test.ready(button("replayPage").dataSet?.focus===p.point?.minute && p.tab===8)) {
                        button("replayFocus").clicked()
                        button("replayPrev").clicked()
                        if (button("replayPage").frame!==null) console.log("TEST FAILED missing minute")
                        button("replayNext").clicked()
                        if (!button("replayPage").marked) console.log("TEST FAILED marker")
                        button("rate4").clicked()
                        button("replayPlay").clicked()
                    }
                    break
                case 30:
                    if (test.ready(button("replayPage").position>button("replayPage").focusIndex)) {
                        button("replayPlay").clicked()
                        button("radius5").clicked()
                    }
                    break
                case 31:
                    if (test.ready(button("replayPage").count===11 && !button("replayPage").playing)) {
                        button("replayFocus").clicked()
                        button("replayInspect").clicked()
                    }
                    break
                case 32:
                    if (test.ready(p.held && p.point?.cpu===95 && p.tab===0)) button("incidents").clicked()
                    break
                case 33:
                    if (test.ready(p.summary.includes("CPU 95%"))) {
                        button("report").cursorPosition=p.summary.indexOf("CPU 95%")
                        button("reportReplay").clicked()
                    }
                    break
                case 34:
                    if (test.ready(p.tab===8 && button("replayPage").dataSet?.markers.length===1)) {
                        button("replayBack").clicked()
                        button("alerts").clicked()
                    }
                    break
                case 35:
                    if (test.ready(button("alertReplay").enabled)) button("alertReplay").clicked()
                    break
                case 36:
                    if (test.ready(p.tab===8 && button("replayPage").dataSet?.markers.length===1)) {
                        button("timeline").clicked()
                        p.jump(60,0)
                    }
                    break
                case 37:
                    if (test.ready(p.points.length>50 && p.tab===0)) {
                        let chart=button("chartSelection")
                        driver.mouseWheel(chart,chart.width/4,chart.height/2,0,120)
                    }
                    break
                case 38:
                    if (test.ready(p.span===30 && p.points.length===30 && p.offset>=22 && p.offset<=23)) {
                        let chart=button("chartSelection")
                        driver.mouseDrag(chart,0.2*chart.width,chart.height/2,0.5*chart.width,0)
                    }
                    break
                case 39:
                    if (test.ready(p.span>=15 && p.span<=16 && p.points.length===p.span)) {
                        let chart=button("chartSelection")
                        driver.mouseClick(chart,0.5*chart.width,chart.height/2)
                    }
                    break
                case 40:
                    if (test.ready(p.held && p.point)) {
                        button("openReplay").clicked()
                    }
                    break
                case 41:
                    if (test.ready(button("replayExport").enabled)) button("replayExport").clicked()
                    break
                case 42:
                    if (test.ready(button("exportPage").preview?.columns.length===6)) {
                        button("exportjson").clicked()
                        button("includeutc").clicked()
                        button("includedisk").clicked()
                    }
                    break
                case 43:
                    if (test.ready(button("exportPage").preview?.columns.length===9 && button("exportSave").enabled)) button("exportSave").clicked()
                    break
                case 44:
                    if (test.ready(button("exportPage").saved.endsWith(".json"))) {
                        button("exportBack").clicked()
                        button("incidents").clicked()
                    }
                    break
                case 45:
                    if (test.ready(button("openExport").enabled)) button("openExport").clicked()
                    break
                case 46:
                    if (test.ready(button("exportPage").preview?.columns.length===6 && button("exportSave").enabled)) button("exportSave").clicked()
                    break
                case 47:
                    if (test.ready(button("exportPage").saved.endsWith(".html"))) {
                        button("exportBack").clicked()
                        button("openCaptures").clicked()
                    }
                    break
                case 48:
                    if (test.ready(button("capturePage").marks.length===1)) button("captureRow0").clicked()
                    break
                case 49:
                    if (test.ready(button("replayPage").seconds && button("replayPage").count===121)) {
                        button("replayFocus").clicked()
                        if (!button("replayPage").marked || button("replayPage").frame.cpu!==95) console.log("TEST FAILED focus")
                        button("replayPrev").clicked()
                        if (button("replayPage").frame!==null) console.log("TEST FAILED gap")
                        button("replayNext").clicked()
                        button("replayInspect").clicked()
                    }
                    break
                case 50:
                    if (test.ready(p.held && p.point?.cpu===95 && p.tab===0)) {
                        if (p.clean([{minute:1,cpu:"<img>"}]).length !== 0) console.log("TEST FAILED input")
                        else console.log("TEST PASSED")
                        Qt.quit()
                    }
            }
        }
    }
}
