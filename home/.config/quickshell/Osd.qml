import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pipewire

PanelWindow {
    id: root
    property bool locked: false
    property bool shown: false
    property bool ready: false

    property string icon: ""
    property string label: "Output"
    property string valueText: "0%"
    property real level: 0
    property color accent: Theme.blue
    property bool muted: false

    property int lastBrightness: -1
    property int maxBrightness: 19200
    property int brightnessDisplay: 0

    screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null

    anchors {
        bottom: true
        left: true
        right: true
    }

    implicitHeight: 84
    color: "transparent"
    exclusiveZone: 0
    visible: shown && !locked

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-osd"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var source: Pipewire.defaultAudioSource

    PwObjectTracker {
        objects: [Pipewire.defaultAudioSink, Pipewire.defaultAudioSource]
    }

    // Ignore the initial volume/mute population at startup.
    Timer {
        interval: 1500
        running: true
        onTriggered: root.ready = true
    }

    Timer {
        id: hideTimer
        interval: 1600
        onTriggered: root.shown = false
    }

    Connections {
        target: Pipewire.defaultAudioSink ? Pipewire.defaultAudioSink.audio : null
        function onVolumesChanged() {
            if (root.ready) root.showVolume()
        }
        function onMutedChanged() {
            if (root.ready) root.showVolume()
        }
    }

    Connections {
        target: Pipewire.defaultAudioSource ? Pipewire.defaultAudioSource.audio : null
        function onVolumesChanged() {
            if (root.ready) root.showMicrophone()
        }
        function onMutedChanged() {
            if (root.ready) root.showMicrophone()
        }
    }

    FileView {
        id: brightnessFile
        path: "/sys/class/backlight/intel_backlight/brightness"
        watchChanges: true
        blockLoading: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.handleBrightnessFile()
        onTextChanged: root.handleBrightnessFile()
    }

    FileView {
        id: maxBrightnessFile
        path: "/sys/class/backlight/intel_backlight/max_brightness"
        blockLoading: true
        printErrors: false
        onLoaded: {
            const v = parseInt(maxBrightnessFile.text().trim())
            if (!isNaN(v) && v > 0) root.maxBrightness = v
        }
    }

    function showVolume() {
        if (!root.sink || !root.sink.audio) return
        const muted = root.sink.audio.muted
        const vol = root.sink.audio.volume
        root.icon = muted ? "" : ""
        root.label = "Output"
        root.muted = muted
        root.level = muted ? 0 : Math.max(0, Math.min(1, vol))
        root.valueText = muted ? "Muted" : Math.round(vol * 100) + "%"
        root.accent = muted ? Theme.muted : Theme.blue
        root.present()
    }

    function showMicrophone() {
        if (!root.source || !root.source.audio) return
        const muted = root.source.audio.muted
        const vol = root.source.audio.volume
        root.icon = muted ? "" : ""
        root.label = "Microphone"
        root.muted = muted
        root.level = muted ? 0 : Math.max(0, Math.min(1, vol))
        root.valueText = muted ? "Muted" : Math.round(vol * 100) + "%"
        root.accent = muted ? Theme.red : Theme.green
        root.present()
    }

    function showBrightness(percent) {
        root.icon = "󰃠"
        root.label = "Brightness"
        root.muted = false
        root.level = Math.max(0, Math.min(1, percent / 100))
        root.valueText = percent + "%"
        root.accent = Theme.yellow
        root.present()
    }

    function handleBrightnessFile() {
        const v = parseInt(brightnessFile.text().trim())
        if (isNaN(v)) return
        const pct = Math.max(0, Math.min(100, Math.round(v * 100 / (root.maxBrightness || 1))))
        if (root.lastBrightness < 0) {
            root.lastBrightness = pct
            root.brightnessDisplay = pct
            return
        }
        if (pct !== root.lastBrightness) {
            root.lastBrightness = pct
            root.brightnessDisplay = pct
            root.showBrightness(pct)
        }
    }

    function present() {
        root.shown = true
        hideTimer.restart()
    }

    Rectangle {
        id: card
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 22
        width: 300
        height: 62
        radius: 14
        color: Theme.bgPanel
        border.width: 1
        border.color: Theme.border

        Column {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            anchors.topMargin: 9
            anchors.bottomMargin: 10
            spacing: 7

            Item {
                width: parent.width
                height: 22

                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    Text {
                        text: root.icon
                        color: root.accent
                        font.family: Theme.fontFamily
                        font.pixelSize: 18
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                        text: root.label
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                Text {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.valueText
                    color: root.muted ? Theme.muted : Theme.text
                    font.family: Theme.monoFamily
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                }
            }

            Rectangle {
                width: parent.width
                height: 7
                radius: 3.5
                color: Theme.surface

                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, root.level))
                    height: parent.height
                    radius: 3.5
                    color: root.accent
                }
            }
        }
    }
}
