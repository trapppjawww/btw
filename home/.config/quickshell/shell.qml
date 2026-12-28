import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland


ShellRoot {
    id: root
    // Shell root state and IPC.

    property bool launcherOpen: false
    property bool controlCenterOpen: false
    property bool screenLocked: false
    property bool trayMenuOpen: false
    property var trayMenuHandle: null
    property real trayMenuX: 0
    property bool trayTooltipShown: false
    property string trayTooltipTitle: ""
    property string trayTooltipDescription: ""
    property real trayTooltipX: 0
    property bool notificationCenterOpen: false
    property bool doNotDisturb: false
    property bool idleInhibited: false
    property var wallpaperList: []
    property int wallpaperIndex: 0
    property bool wallpaperSlideshow: false
    property int wallpaperIntervalSeconds: 900
    property string savedWallpaperPath: ""
    property string wallpaperFitMode: "crop"
    property var monitorWallpapers: ({})
    property bool stateReady: false
    property string themeMode: "dark"
    property real idleBlankTimeout: 300
    property real idleLockTimeout: 360
    property bool lockOnSuspend: true
    property bool logindSleepPending: false

    FileView {
        id: shellStateFile
        path: Quickshell.statePath("shell-state.json")
        blockLoading: true
        printErrors: false
        onLoaded: {
            try {
                root.applySavedState(JSON.parse(shellStateFile.text()))
            } catch (e) {
                // Ignore corrupted state.
            }
            root.stateReady = true
        }
        onLoadFailed: root.stateReady = true
    }

    function applySavedState(data) {
        if (!data || typeof data !== "object") return
        if (typeof data.doNotDisturb === "boolean") root.doNotDisturb = data.doNotDisturb
        if (typeof data.wallpaperSlideshow === "boolean")
            root.wallpaperSlideshow = data.wallpaperSlideshow
        if (typeof data.wallpaperIntervalSeconds === "number" && data.wallpaperIntervalSeconds > 0)
            root.wallpaperIntervalSeconds = data.wallpaperIntervalSeconds
        if (typeof data.wallpaperPath === "string")
            root.savedWallpaperPath = data.wallpaperPath
        if (typeof data.wallpaperFitMode === "string" && data.wallpaperFitMode.length > 0)
            root.wallpaperFitMode = data.wallpaperFitMode
        if (data.monitorWallpapers && typeof data.monitorWallpapers === "object"
                && !Array.isArray(data.monitorWallpapers)) {
            const map = {}
            for (const key in data.monitorWallpapers) {
                if (typeof data.monitorWallpapers[key] === "string")
                    map[key] = data.monitorWallpapers[key]
            }
            root.monitorWallpapers = map
        }
        if (typeof data.idleBlankTimeout === "number" && data.idleBlankTimeout > 0)
            root.idleBlankTimeout = data.idleBlankTimeout
        if (typeof data.idleLockTimeout === "number" && data.idleLockTimeout > 0)
            root.idleLockTimeout = data.idleLockTimeout
        if (typeof data.lockOnSuspend === "boolean")
            root.lockOnSuspend = data.lockOnSuspend
        if (data.themeMode === "light" || data.themeMode === "dark")
            root.themeMode = data.themeMode
        root.applySavedWallpaper()
    }

    function applySavedWallpaper() {
        if (!root.savedWallpaperPath || root.wallpaperList.length === 0) return
        const idx = root.wallpaperList.indexOf(root.savedWallpaperPath)
        if (idx >= 0) root.wallpaperIndex = idx
    }

    function saveShellState() {
        if (!root.stateReady) return
        const wp = root.wallpaperList.length > 0
                   && root.wallpaperIndex >= 0
                   && root.wallpaperIndex < root.wallpaperList.length
                   ? root.wallpaperList[root.wallpaperIndex]
                   : root.savedWallpaperPath
        shellStateFile.setText(JSON.stringify({
            doNotDisturb: root.doNotDisturb,
            wallpaperPath: wp,
            wallpaperSlideshow: root.wallpaperSlideshow,
            wallpaperIntervalSeconds: root.wallpaperIntervalSeconds,
            wallpaperFitMode: root.wallpaperFitMode,
            monitorWallpapers: root.monitorWallpapers,
            idleBlankTimeout: root.idleBlankTimeout,
            idleLockTimeout: root.idleLockTimeout,
            lockOnSuspend: root.lockOnSuspend,
            themeMode: root.themeMode
        }))
    }

    onDoNotDisturbChanged: root.saveShellState()
    onWallpaperSlideshowChanged: root.saveShellState()
    onWallpaperIntervalSecondsChanged: root.saveShellState()
    onWallpaperIndexChanged: {
        if (root.wallpaperList.length > 0
                && root.wallpaperIndex >= 0
                && root.wallpaperIndex < root.wallpaperList.length) {
            root.savedWallpaperPath = root.wallpaperList[root.wallpaperIndex]
        }
        root.saveShellState()
    }
    onWallpaperFitModeChanged: root.saveShellState()
    onMonitorWallpapersChanged: root.saveShellState()
    onIdleBlankTimeoutChanged: root.saveShellState()
    onIdleLockTimeoutChanged: root.saveShellState()
    onLockOnSuspendChanged: root.saveShellState()
    onThemeModeChanged: {
        Theme.mode = root.themeMode
        root.saveShellState()
    }

    IdleMonitor {
        id: blankMonitor
        timeout: root.idleBlankTimeout
        respectInhibitors: true
        onIsIdleChanged: {
            if (isIdle && !root.screenLocked) {
                Quickshell.execDetached(["niri", "msg", "action", "power-off-monitors"])
            }
        }
    }

    IdleMonitor {
        id: lockMonitor
        timeout: root.idleLockTimeout
        respectInhibitors: true
        onIsIdleChanged: {
            if (isIdle && !root.screenLocked) {
                root.controlCenterOpen = false
                root.launcherOpen = false
                root.trayMenuOpen = false
                root.notificationCenterOpen = false
                root.screenLocked = true
            }
        }
    }

    Process {
        id: logindMonitor
        command: [
            "dbus-monitor", "--system",
            "type='signal',interface='org.freedesktop.login1.Manager',member='PrepareForSleep'"
        ]
        running: true
        stdout: SplitParser {
            onRead: data => root.handleLogindLine(data)
        }
    }

    function handleLogindLine(line) {
        const text = String(line)
        if (text.indexOf("member=PrepareForSleep") >= 0) {
            root.logindSleepPending = true
            return
        }
        if (root.logindSleepPending && text.indexOf("boolean ") >= 0) {
            const sleeping = text.indexOf("boolean true") >= 0
            root.logindSleepPending = false
            if (sleeping && root.lockOnSuspend && !root.screenLocked) {
                root.controlCenterOpen = false
                root.launcherOpen = false
                root.trayMenuOpen = false
                root.notificationCenterOpen = false
                root.screenLocked = true
            }
        }
    }

    Process {
        id: wallpaperScan
        command: [
            "sh", "-c",
            "dir=\"$HOME/.config/btw/wallpapers\"; " +
            "[ -d \"$dir\" ] || dir=\"$HOME/.config/btw\"; " +
            "find -L \"$dir\" -maxdepth 1 -type f \\( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' \\) -print 2>/dev/null | sort"
        ]
        stdout: StdioCollector {
            id: wallpaperScanOut
            waitForEnd: true
            onStreamFinished: {
                let list = wallpaperScanOut.text.trim()
                    .split(/\r?\n/)
                    .filter(line => line.length > 0)
                if (list.length === 0) {
                    list = [Quickshell.env("HOME") + "/.config/btw/wallpaper.png"]
                }
                root.wallpaperList = list
                if (root.wallpaperIndex >= list.length || root.wallpaperIndex < 0)
                    root.wallpaperIndex = 0
                root.applySavedWallpaper()
            }
        }
    }

    // BlueZ pairing agent for control-center prompts.
    Process {
        id: btAgentProcess
        command: [Quickshell.env("HOME") + "/.local/bin/qs-bt-agent"]
        running: true
    }

    Timer {
        id: wallpaperTimer
        interval: root.wallpaperIntervalSeconds * 1000
        running: root.wallpaperSlideshow && root.wallpaperList.length > 1
        repeat: true
        onTriggered: root.nextWallpaper()
    }

    function assignMonitorWallpaper(screenName, path) {
        if (!screenName) return
        const next = {}
        for (const key in root.monitorWallpapers)
            next[key] = root.monitorWallpapers[key]
        if (!path || path.length === 0) delete next[screenName]
        else next[screenName] = path
        root.monitorWallpapers = next
    }

    function nextWallpaper() {
        if (root.wallpaperList.length === 0) return
        root.wallpaperIndex = (root.wallpaperIndex + 1) % root.wallpaperList.length
    }

    function prevWallpaper() {
        if (root.wallpaperList.length === 0) return
        root.wallpaperIndex = (root.wallpaperIndex - 1 + root.wallpaperList.length) % root.wallpaperList.length
    }

    Component.onCompleted: {
        Theme.mode = root.themeMode
        wallpaperScan.running = true
    }

    Variants {
        model: Quickshell.screens
        Wallpaper {
            readonly property string screenName:
                modelData && modelData.name ? modelData.name : ""
            readonly property string assignedWallpaper:
                root.monitorWallpapers && screenName
                && root.monitorWallpapers[screenName]
                ? root.monitorWallpapers[screenName] : ""
            source: assignedWallpaper !== ""
                    ? assignedWallpaper
                    : ((root.wallpaperList.length > 0
                        && root.wallpaperIndex >= 0
                        && root.wallpaperIndex < root.wallpaperList.length)
                       ? root.wallpaperList[root.wallpaperIndex] : "")
            fitMode: root.wallpaperFitMode
        }
    }

    Variants {
        model: Quickshell.screens
        Bar {
            idleInhibited: root.idleInhibited
            doNotDisturb: root.doNotDisturb
            onLauncherRequested: {
                root.controlCenterOpen = false
                root.trayMenuOpen = false
                root.notificationCenterOpen = false
                root.launcherOpen = !root.launcherOpen
            }
            onControlCenterRequested: {
                root.launcherOpen = false
                root.trayMenuOpen = false
                root.notificationCenterOpen = false
                root.controlCenterOpen = !root.controlCenterOpen
            }
            onNotificationCenterRequested: {
                root.launcherOpen = false
                root.controlCenterOpen = false
                root.trayMenuOpen = false
                root.notificationCenterOpen = !root.notificationCenterOpen
            }
            onTrayMenuRequested: (handle, x) => {
                root.launcherOpen = false
                root.controlCenterOpen = false
                root.notificationCenterOpen = false
                root.trayTooltipShown = false
                root.trayMenuHandle = handle
                root.trayMenuX = x
                root.trayMenuOpen = true
            }
            onTrayTooltipRequested: (title, description, x) => {
                root.trayTooltipTitle = title
                root.trayTooltipDescription = description
                root.trayTooltipX = x
                root.trayTooltipShown = true
            }
            onTrayTooltipDismissed: root.trayTooltipShown = false
        }
    }

    TrayMenu {
        open: root.trayMenuOpen
        menuHandle: root.trayMenuHandle
        anchorX: root.trayMenuX
        onCloseRequested: root.trayMenuOpen = false
    }

    PanelWindow {
        id: trayTooltipWindow
        screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
        property string title: root.trayTooltipTitle
        property string description: root.trayTooltipDescription
        property real anchorX: root.trayTooltipX
        property real contentWidth: Math.max(80, Math.min(320,
            Math.max(title.length, description.length) * 7 + 20))
        property real clampedX: {
            const sw = screen ? screen.width : 1920
            return Math.max(6, Math.min(sw - contentWidth - 6,
                                       Math.round(anchorX) - Math.round(contentWidth / 2)))
        }

        anchors {
            top: true
            left: true
        }
        margins {
            top: 8
            left: clampedX
        }
        implicitWidth: contentWidth
        implicitHeight: tooltipColumn.implicitHeight + 12
        color: "transparent"
        exclusiveZone: 0
        visible: root.trayTooltipShown && (title !== "" || description !== "")

        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell-tray-tooltip"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Rectangle {
            anchors.fill: parent
            radius: 8
            color: Theme.bgPanel
            border.width: 1
            border.color: Theme.border

            Column {
                id: tooltipColumn
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                anchors.topMargin: 6
                spacing: 2

                Text {
                    visible: trayTooltipWindow.title !== ""
                    width: parent.width
                    text: trayTooltipWindow.title
                    color: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }

                Text {
                    visible: trayTooltipWindow.description !== ""
                    width: parent.width
                    text: trayTooltipWindow.description
                    color: Theme.subtext
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    wrapMode: Text.WordWrap
                }
            }
        }
    }

    Notifications {
        historyOpen: root.notificationCenterOpen
        doNotDisturb: root.doNotDisturb
        onCloseHistoryRequested: root.notificationCenterOpen = false
        onDndToggled: root.doNotDisturb = !root.doNotDisturb
    }

    Launcher {
        open: root.launcherOpen
        onCloseRequested: root.launcherOpen = false
    }

    ControlCenter {
        open: root.controlCenterOpen
        onBluetoothPromptRequested: {
            if (!root.screenLocked) {
                root.launcherOpen = false
                root.trayMenuOpen = false
                root.notificationCenterOpen = false
                root.controlCenterOpen = true
            }
        }
        idleInhibited: root.idleInhibited
        wallpaperList: root.wallpaperList
        wallpaperIndex: root.wallpaperIndex
        wallpaperSlideshow: root.wallpaperSlideshow
        wallpaperInterval: root.wallpaperIntervalSeconds
        wallpaperFitMode: root.wallpaperFitMode
        monitorWallpapers: root.monitorWallpapers
        idleBlankTimeout: root.idleBlankTimeout
        idleLockTimeout: root.idleLockTimeout
        lockOnSuspend: root.lockOnSuspend
        themeMode: root.themeMode
        onCloseRequested: root.controlCenterOpen = false
        onLockRequested: root.screenLocked = true
        onLauncherRequested: root.launcherOpen = true
        onIdleInhibitToggled: root.idleInhibited = !root.idleInhibited
        onWallpaperNextRequested: root.nextWallpaper()
        onWallpaperPrevRequested: root.prevWallpaper()
        onWallpaperSlideshowToggled: root.wallpaperSlideshow = !root.wallpaperSlideshow
        onWallpaperIntervalRequested: seconds => root.wallpaperIntervalSeconds = seconds
        onWallpaperFitModeRequested: mode => root.wallpaperFitMode = mode
        onMonitorWallpaperAssignRequested: (screenName, path) => root.assignMonitorWallpaper(screenName, path)
        onMonitorWallpaperClearRequested: screenName => root.assignMonitorWallpaper(screenName, "")
        onIdleBlankTimeoutRequested: seconds => {
            root.idleBlankTimeout = seconds
            if (root.idleLockTimeout < seconds)
                root.idleLockTimeout = seconds
        }
        onIdleLockTimeoutRequested: seconds => {
            root.idleLockTimeout = Math.max(seconds, root.idleBlankTimeout)
        }
        onLockOnSuspendToggled: root.lockOnSuspend = !root.lockOnSuspend
        onThemeModeRequested: mode => root.themeMode = mode
    }

    Lock {
        lockRequested: root.screenLocked
        onUnlockRequested: root.screenLocked = false
    }

    Osd {
        locked: root.screenLocked
    }

    PolkitPrompt {}

    IpcHandler {
        target: "shell"

        function toggleLauncher() {
            root.controlCenterOpen = false
            root.notificationCenterOpen = false
            root.trayMenuOpen = false
            root.launcherOpen = !root.launcherOpen
        }

        function openLauncher() {
            root.controlCenterOpen = false
            root.notificationCenterOpen = false
            root.trayMenuOpen = false
            root.launcherOpen = true
        }

        function closeLauncher() {
            root.launcherOpen = false
        }

        function toggleControlCenter() {
            root.launcherOpen = false
            root.notificationCenterOpen = false
            root.trayMenuOpen = false
            root.controlCenterOpen = !root.controlCenterOpen
        }

        function toggleNotifications() {
            root.launcherOpen = false
            root.controlCenterOpen = false
            root.trayMenuOpen = false
            root.notificationCenterOpen = !root.notificationCenterOpen
        }

        function closeNotifications() {
            root.notificationCenterOpen = false
        }

        function toggleDnd() {
            root.doNotDisturb = !root.doNotDisturb
        }

        function lock() {
            root.controlCenterOpen = false
            root.launcherOpen = false
            root.trayMenuOpen = false
            root.notificationCenterOpen = false
            root.screenLocked = true
        }

        function toggleIdleInhibit() {
            root.idleInhibited = !root.idleInhibited
        }

        function nextWallpaper() {
            root.nextWallpaper()
        }

        function prevWallpaper() {
            root.prevWallpaper()
        }

        function toggleWallpaperSlideshow() {
            root.wallpaperSlideshow = !root.wallpaperSlideshow
        }

        function rescanWallpapers() {
            wallpaperScan.running = true
        }
    }
}


