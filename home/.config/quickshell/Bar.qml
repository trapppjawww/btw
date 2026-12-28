import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.SystemTray
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Networking

PanelWindow {
    id: bar
    required property var modelData
    screen: modelData

    property bool idleInhibited: false
    property bool doNotDisturb: false
    signal launcherRequested()
    signal controlCenterRequested()
    signal notificationCenterRequested()
    signal trayMenuRequested(var handle, real x)
    signal trayTooltipRequested(string title, string description, real x)
    signal trayTooltipDismissed()

    IdleInhibitor {
        enabled: bar.idleInhibited
        window: bar
    }

    anchors {
        top: true
        left: true
        right: true
    }

    implicitHeight: 34
    exclusiveZone: 34
    color: Theme.bgTranslucent

    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "quickshell-bar"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    property var workspaces: []
    property string cpuText: "--"
    property string memText: "--"
    property string tempText: "--"
    property bool showTrayMenu: false
    property var keyboardLayouts: ({ names: [], current_idx: 0 })
    property bool capsLock: false
    property bool numLock: false
    property string capsLedPath: ""
    property string numLedPath: ""

    readonly property string screenName: modelData.name
    readonly property var visibleWorkspaces:
        workspaces.filter(w => w.output === screenName).sort((a, b) => a.idx - b.idx)
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var source: Pipewire.defaultAudioSource
    readonly property string layoutLabel: {
        const names = keyboardLayouts.names || []
        if (names.length === 0) return "--"
        const cur = names[keyboardLayouts.current_idx] || names[0]
        const m = cur.match(/\(([^)]+)\)/)
        return m ? m[1] : cur
    }

    PwObjectTracker {
        objects: [Pipewire.defaultAudioSink, Pipewire.defaultAudioSource]
    }

    function wsCopy(w, changes) {
        var copy = {
            id: w.id,
            idx: w.idx,
            name: w.name,
            output: w.output,
            is_urgent: w.is_urgent,
            is_active: w.is_active,
            is_focused: w.is_focused,
            active_window_id: w.active_window_id
        }
        if (changes) {
            for (var k in changes) copy[k] = changes[k]
        }
        return copy
    }

    // Niri workspace state + event stream.
    Process {
        id: niriEvents
        command: ["niri", "msg", "--json", "event-stream"]
        running: true
        stdout: SplitParser {
            onRead: data => {
                try {
                    const event = JSON.parse(data)
                    if (event.WorkspacesChanged) {
                        bar.workspaces = event.WorkspacesChanged.workspaces
                    } else if (event.WorkspaceActivated) {
                        const e = event.WorkspaceActivated
                        bar.workspaces = bar.workspaces.map(w => {
                            if (w.id === e.id) {
                                return bar.wsCopy(w, { is_focused: e.focused, is_active: e.focused })
                            }
                            return e.focused ? bar.wsCopy(w, { is_focused: false, is_active: false }) : w
                        })
                    } else if (event.WorkspaceUrgencyChanged) {
                        const e = event.WorkspaceUrgencyChanged
                        bar.workspaces = bar.workspaces.map(w =>
                            w.id === e.id ? bar.wsCopy(w, { is_urgent: e.urgent }) : w)
                    } else if (event.KeyboardLayoutsChanged) {
                        bar.keyboardLayouts = event.KeyboardLayoutsChanged.keyboard_layouts
                    }
                } catch (e) {
                    // Ignore partial/malformed lines.
                }
            }
        }
    }

    Process {
        id: niriAction
    }

    function runNiri(args) {
        niriAction.command = ["niri", "msg"].concat(args)
        niriAction.running = true
    }

    Process {
        id: ledDiscover
        command: [
            "sh", "-c",
            "ls /sys/class/leds/*::capslock/brightness 2>/dev/null | head -n1; " +
            "ls /sys/class/leds/*::numlock/brightness 2>/dev/null | head -n1"
        ]
        stdout: StdioCollector {
            id: ledDiscoverOut
            waitForEnd: true
            onStreamFinished: {
                const lines = ledDiscoverOut.text.trim().split(/\r?\n/)
                bar.capsLedPath = lines[0] || ""
                bar.numLedPath = lines[1] || ""
            }
        }
    }

    FileView {
        id: capsLedFile
        path: bar.capsLedPath
        blockLoading: true
        printErrors: false
        onLoaded: bar.capsLock = capsLedFile.text().trim() === "1"
        onTextChanged: bar.capsLock = capsLedFile.text().trim() === "1"
    }

    FileView {
        id: numLedFile
        path: bar.numLedPath
        blockLoading: true
        printErrors: false
        onLoaded: bar.numLock = numLedFile.text().trim() === "1"
        onTextChanged: bar.numLock = numLedFile.text().trim() === "1"
    }

    // LED sysfs attributes do not emit inotify events, so refresh them.
    Timer {
        interval: 400
        running: true
        repeat: true
        onTriggered: {
            if (bar.capsLedPath !== "") capsLedFile.reload()
            if (bar.numLedPath !== "") numLedFile.reload()
        }
    }

    Component.onCompleted: ledDiscover.running = true

    // Poll CPU, memory and package temperature in one shell invocation.
    Process {
        id: statsProcess
        command: [
            "sh", "-c",
            "top -bn1 | awk '/^%Cpu/ {printf \"%d \", 100-$8}'; " +
            "free | awk '/^Mem:/ {printf \"%d \", int($3*100/$2)}'; " +
            "sensors 2>/dev/null | awk '/^Tccd1:/ {gsub(/[+°C]/,\"\",$2); ccd=$2} /^Tctl:/ {gsub(/[+°C]/,\"\",$2); ctl=$2} /Package id 0:/ {gsub(/[+°C]/,\"\",$4); pkg=$4} END {v=pkg; if (v==\"\") v=ccd; if (v==\"\") v=ctl; if (v!=\"\") printf \"%d\", int(v)}'"
        ]
        stdout: StdioCollector {
            id: statsOut
            waitForEnd: true
            onStreamFinished: {
                const parts = statsOut.text.trim().split(/\s+/)
                if (parts.length >= 1) bar.cpuText = parts[0]
                if (parts.length >= 2) bar.memText = parts[1]
                if (parts.length >= 3) bar.tempText = parts[2]
            }
        }
    }

    Timer {
        interval: 2000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: statsProcess.running = true
    }

    // Bottom accent border.
    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 2
        color: Theme.border
    }

    // ---------- Left: workspaces ----------
    Row {
        id: leftSection
        anchors.left: parent.left
        anchors.leftMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4

        Item {
            width: 28
            height: 26

            Rectangle {
                anchors.fill: parent
                radius: 7
                color: launcherArea.containsMouse ? Theme.surfaceAlt : "transparent"

                Text {
                    anchors.centerIn: parent
                    text: "󰀻"
                    color: Theme.cyan
                    font.family: Theme.fontFamily
                    font.pixelSize: 17
                }
            }

            MouseArea {
                id: launcherArea
                anchors.fill: parent
                hoverEnabled: true
                onClicked: bar.launcherRequested()
            }
        }

        Repeater {
            model: bar.visibleWorkspaces

            Item {
                id: wsDelegate
                required property var modelData
                width: Math.max(28, wsLabel.implicitWidth + 16)
                height: 26

                readonly property bool active: modelData.is_focused || modelData.is_active
                readonly property bool urgent: modelData.is_urgent

                Rectangle {
                    anchors.fill: parent
                    radius: 7
                    color: wsDelegate.urgent ? Theme.red
                         : wsDelegate.active ? Theme.blue
                         : wsHover.containsMouse ? Theme.surfaceAlt
                         : "transparent"
                }

                Text {
                    id: wsLabel
                    anchors.centerIn: parent
                    text: wsDelegate.modelData.name ? wsDelegate.modelData.name : ("" + wsDelegate.modelData.idx)
                    color: wsDelegate.active ? Theme.bg : Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    font.bold: wsDelegate.active
                }

                MouseArea {
                    id: wsHover
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: bar.runNiri(["action", "focus-workspace", "" + wsDelegate.modelData.idx])
                }
            }
        }

        // Keyboard layout + Caps/Num Lock indicators
        Rectangle {
            id: kbdPill
            width: kbdRow.implicitWidth + 16
            height: 26
            radius: 7
            color: Theme.surface

            Row {
                id: kbdRow
                anchors.centerIn: parent
                spacing: 5

                Text {
                    text: ""
                    color: Theme.subtext
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                    text: bar.layoutLabel
                    color: Theme.text
                    font.family: Theme.monoFamily
                    font.pixelSize: 12
                    anchors.verticalCenter: parent.verticalCenter
                }

                Rectangle {
                    visible: bar.capsLock
                    width: 32
                    height: 16
                    radius: 4
                    color: Theme.yellow
                    anchors.verticalCenter: parent.verticalCenter

                    Text {
                        anchors.centerIn: parent
                        text: "CAPS"
                        color: Theme.bg
                        font.family: Theme.fontFamily
                        font.pixelSize: 8
                        font.weight: Font.Bold
                    }
                }

                Rectangle {
                    visible: bar.numLock
                    width: 28
                    height: 16
                    radius: 4
                    color: Theme.green
                    anchors.verticalCenter: parent.verticalCenter

                    Text {
                        anchors.centerIn: parent
                        text: "NUM"
                        color: Theme.bg
                        font.family: Theme.fontFamily
                        font.pixelSize: 8
                        font.weight: Font.Bold
                    }
                }
            }
        }
    }

    // ---------- Center: clock ----------
    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    Rectangle {
        id: clockPill
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        width: clockRow.implicitWidth + 24
        height: 26
        radius: 7
        color: Theme.surface

        Row {
            id: clockRow
            anchors.centerIn: parent
            spacing: 6

            Text {
                text: ""
                color: Theme.cyan
                font.family: Theme.fontFamily
                font.pixelSize: 13
                anchors.verticalCenter: parent.verticalCenter
            }

            Text {
                text: Qt.formatDateTime(clock.date, "HH:mm")
                color: Theme.text
                font.family: Theme.monoFamily
                font.pixelSize: 13
                font.weight: Font.DemiBold
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }

    // ---------- Right: status modules ----------
    Row {
        id: rightSection
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4

        // CPU
        Item {
            width: cpuRow.implicitWidth + 16
            height: 26
            Row {
                id: cpuRow
                anchors.centerIn: parent
                spacing: 4
                Text {
                    text: ""
                    color: Theme.mauve
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    text: bar.cpuText + "%"
                    color: Theme.text
                    font.family: Theme.monoFamily
                    font.pixelSize: 12
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }

        // Memory
        Item {
            width: memRow.implicitWidth + 16
            height: 26
            Row {
                id: memRow
                anchors.centerIn: parent
                spacing: 4
                Text {
                    text: ""
                    color: Theme.green
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    text: bar.memText + "%"
                    color: Theme.text
                    font.family: Theme.monoFamily
                    font.pixelSize: 12
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }

        // Temperature
        Item {
            width: tempRow.implicitWidth + 16
            height: 26
            Row {
                id: tempRow
                anchors.centerIn: parent
                spacing: 4
                Text {
                    text: ""
                    color: Theme.yellow
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    text: bar.tempText + "°C"
                    color: Theme.text
                    font.family: Theme.monoFamily
                    font.pixelSize: 12
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }

        // Network
        Rectangle {
            id: netPill
            width: netRow.implicitWidth + 16
            height: 26
            radius: 7
            color: netArea.containsMouse ? Theme.surfaceAlt : Theme.surface

            Row {
                id: netRow
                anchors.centerIn: parent
                spacing: 5
                Text {
                    text: ""
                    color: Theme.cyan
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    text: netPill.networkLabel
                    color: Theme.text
                    font.family: Theme.monoFamily
                    font.pixelSize: 12
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            MouseArea {
                id: netArea
                anchors.fill: parent
                hoverEnabled: true
                onClicked: bar.controlCenterRequested()
            }

            readonly property var devices: Networking.devices.values
            readonly property var activeDevice: devices.find(d => d.connected) || devices[0]
            readonly property var connectedNetwork: {
                if (!activeDevice || !activeDevice.networks) return null
                const nets = activeDevice.networks.values
                return nets ? nets.find(n => n.connected) : null
            }
            readonly property string networkLabel: {
                if (connectedNetwork && connectedNetwork.name) return connectedNetwork.name
                if (activeDevice && activeDevice.address) return activeDevice.address
                return "offline"
            }
        }

        // Volume
        Rectangle {
            id: volPill
            width: volRow.implicitWidth + 16
            height: 26
            radius: 7
            color: volArea.containsMouse ? Theme.surfaceAlt : "transparent"

            Row {
                id: volRow
                anchors.centerIn: parent
                spacing: 4

                Text {
                    text: (bar.sink && bar.sink.audio && bar.sink.audio.muted) ? "" : ""
                    color: (bar.sink && bar.sink.audio && bar.sink.audio.muted) ? Theme.muted : Theme.blue
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                    text: bar.sink && bar.sink.audio
                          ? Math.round(bar.sink.audio.volume * 100) + "%"
                          : "--"
                    color: Theme.text
                    font.family: Theme.monoFamily
                    font.pixelSize: 12
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            MouseArea {
                id: volArea
                anchors.fill: parent
                hoverEnabled: true
                onClicked: {
                    if (bar.sink && bar.sink.audio)
                        bar.sink.audio.muted = !bar.sink.audio.muted
                }
                onWheel: wheel => {
                    if (!bar.sink || !bar.sink.audio) return
                    const step = wheel.angleDelta.y > 0 ? 0.05 : -0.05
                    bar.sink.audio.muted = false
                    bar.sink.audio.volume = Math.max(0, Math.min(1.5, bar.sink.audio.volume + step))
                }
            }
        }

        // Microphone
        Rectangle {
            id: micPill
            width: micRow.implicitWidth + 16
            height: 26
            radius: 7
            color: micArea.containsMouse ? Theme.surfaceAlt : "transparent"

            Row {
                id: micRow
                anchors.centerIn: parent
                spacing: 4

                Text {
                    text: (bar.source && bar.source.audio && bar.source.audio.muted) ? "" : ""
                    color: (bar.source && bar.source.audio && bar.source.audio.muted) ? Theme.red : Theme.green
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                    text: bar.source && bar.source.audio
                          ? Math.round(bar.source.audio.volume * 100) + "%"
                          : "--"
                    color: Theme.text
                    font.family: Theme.monoFamily
                    font.pixelSize: 12
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            MouseArea {
                id: micArea
                anchors.fill: parent
                hoverEnabled: true
                onClicked: {
                    if (bar.source && bar.source.audio)
                        bar.source.audio.muted = !bar.source.audio.muted
                }
                onWheel: wheel => {
                    if (!bar.source || !bar.source.audio) return
                    const step = wheel.angleDelta.y > 0 ? 0.05 : -0.05
                    bar.source.audio.muted = false
                    bar.source.audio.volume = Math.max(0, Math.min(1.5, bar.source.audio.volume + step))
                }
            }
        }

        // Battery
        Rectangle {
            id: batPill
            visible: UPower.displayDevice && UPower.displayDevice.ready
                     && UPower.displayDevice.isLaptopBattery
            width: batRow.implicitWidth + 16
            height: 26
            radius: 7
            color: batArea.containsMouse ? Theme.surfaceAlt : "transparent"

            readonly property real pct: UPower.displayDevice
                                       ? UPower.displayDevice.percentage * 100 : 0
            readonly property string icon: {
                if (!UPower.displayDevice) return ""
                if (UPower.displayDevice.state === UPowerDeviceState.Charging) return ""
                if (pct >= 90) return ""
                if (pct >= 70) return ""
                if (pct >= 40) return ""
                if (pct >= 20) return ""
                return ""
            }

            Row {
                id: batRow
                anchors.centerIn: parent
                spacing: 4
                Text {
                    text: batPill.icon
                    color: batPill.pct <= 15 ? Theme.red : Theme.green
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    text: Math.round(batPill.pct) + "%"
                    color: Theme.text
                    font.family: Theme.monoFamily
                    font.pixelSize: 12
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            MouseArea {
                id: batArea
                anchors.fill: parent
                hoverEnabled: true
                onClicked: bar.controlCenterRequested()
            }
        }

        // System tray
        Item {
            id: trayBox
            visible: trayRepeater.count > 0
            width: trayRow.implicitWidth + 16
            height: 26

            Row {
                id: trayRow
                anchors.centerIn: parent
                spacing: 6

                Repeater {
                    id: trayRepeater
                    model: SystemTray.items

                    Item {
                        id: trayItem
                        required property SystemTrayItem modelData
                        width: 18
                        height: 18
                        anchors.verticalCenter: parent.verticalCenter

                        Image {
                            anchors.fill: parent
                            source: trayItem.modelData.icon || ""
                            sourceSize.width: 18
                            sourceSize.height: 18
                            fillMode: Image.PreserveAspectFit
                            smooth: true
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                            onEntered: {
                                const item = trayItem.modelData
                                const title = item.tooltipTitle || item.title
                                              || item.id || ""
                                const desc = item.tooltipDescription || ""
                                if (title !== "" || desc !== "") {
                                    const pos = mapToItem(null, width / 2, height)
                                    bar.trayTooltipRequested(title, desc, pos.x)
                                }
                            }
                            onExited: bar.trayTooltipDismissed()
                            onClicked: mouse => {
                                bar.trayTooltipDismissed()
                                if (mouse.button === Qt.LeftButton) {
                                    trayItem.modelData.activate()
                                } else if (mouse.button === Qt.MiddleButton) {
                                    trayItem.modelData.secondaryActivate()
                                } else if (mouse.button === Qt.RightButton
                                           && trayItem.modelData.hasMenu) {
                                    const pos = mapToItem(null, mouse.x, mouse.y)
                                    bar.trayMenuRequested(trayItem.modelData.menu, pos.x)
                                }
                            }
                        }
                    }
                }
            }
        }

        // Notifications / DND button
        Item {
            width: 28
            height: 26

            Rectangle {
                anchors.fill: parent
                radius: 7
                color: notifyArea.containsMouse ? Theme.surfaceAlt : "transparent"

                Text {
                    anchors.centerIn: parent
                    text: bar.doNotDisturb ? "" : ""
                    color: bar.doNotDisturb ? Theme.yellow : Theme.subtext
                    font.family: Theme.fontFamily
                    font.pixelSize: 15
                }
            }

            MouseArea {
                id: notifyArea
                anchors.fill: parent
                hoverEnabled: true
                onClicked: bar.notificationCenterRequested()
            }
        }

        // Control center button
        Item {
            width: 28
            height: 26

            Rectangle {
                anchors.fill: parent
                radius: 7
                color: ccArea.containsMouse ? Theme.surfaceAlt : "transparent"

                Text {
                    anchors.centerIn: parent
                    text: "󰒓"
                    color: Theme.subtext
                    font.family: Theme.fontFamily
                    font.pixelSize: 16
                }
            }

            MouseArea {
                id: ccArea
                anchors.fill: parent
                hoverEnabled: true
                onClicked: bar.controlCenterRequested()
            }
        }
    }
}
