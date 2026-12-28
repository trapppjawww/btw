import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Services.Mpris
import Quickshell.Networking
import Quickshell.Bluetooth

PanelWindow {
    id: root
    property bool open: false
    property bool idleInhibited: false
    property var wallpaperList: []
    property int wallpaperIndex: 0
    property bool wallpaperSlideshow: false
    property int wallpaperInterval: 900
    property string wallpaperFitMode: "crop"
    property var monitorWallpapers: ({})
    property real idleBlankTimeout: 300
    property real idleLockTimeout: 360
    property bool lockOnSuspend: true
    property string themeMode: "dark"
    property string page: "main"
    property string pendingPowerAction: ""
    property var pendingForgetNetwork: null
    property var vpnConnections: []
    property bool vpnBusy: false
    property string vpnError: ""
    property string protonVpnStatus: "unavailable"
    property var btPrompt: null
    property string btPromptDismissedId: ""
    property string btPromptInput: ""
    property string btPromptError: ""
    property string mediaPlayerId: ""
    property bool mediaSeeking: false
    property real mediaSeekPreview: 0
    property real mediaPosition: 0
    property real mediaAnchorPos: 0
    property real mediaAnchorTime: Date.now()
    property bool mediaAnchorPlaying: false
    readonly property string pageTitle: page === "audio" ? "Audio"
                                        : page === "network" ? "Wi-Fi"
                                        : page === "bluetooth" ? "Bluetooth"
                                        : page === "wallpaper" ? "Wallpaper"
                                        : page === "media" ? "Media"
                                        : page === "power" ? "Power"
                                        : "Control Center"
    signal closeRequested()
    signal lockRequested()
    signal launcherRequested()
    signal idleInhibitToggled()
    signal wallpaperNextRequested()
    signal wallpaperPrevRequested()
    signal wallpaperSlideshowToggled()
    signal wallpaperIntervalRequested(int seconds)
    signal wallpaperFitModeRequested(string mode)
    signal monitorWallpaperAssignRequested(string screenName, string path)
    signal monitorWallpaperClearRequested(string screenName)
    signal bluetoothPromptRequested()
    signal idleBlankTimeoutRequested(int seconds)
    signal idleLockTimeoutRequested(int seconds)
    signal lockOnSuspendToggled()
    signal themeModeRequested(string mode)

    screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    color: "transparent"
    exclusiveZone: 0
    visible: open

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-control-center"
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    property int brightness: 0
    property var promptNetwork: null
    property string pskText: ""
    property string networkError: ""
    property bool showOutputDevices: false
    property bool showInputDevices: false
    property bool showWifiNetworks: false
    property bool showBluetoothDevices: false
    property var portAvailability: ({})
    property var audioCards: []
    property bool showCardProfiles: false
    property bool echoCancelLoaded: false
    property string echoCancelModuleId: ""
    property bool echoCancelSelectPending: false
    property var sourceBeforeEcho: null
    property var echoCancelNode: null

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var source: Pipewire.defaultAudioSource
    readonly property var audioNodes: {
        const vals = Pipewire.nodes.values || []
        return vals.filter(n => n.audio !== null)
    }
    readonly property var selectedSink: Pipewire.preferredDefaultAudioSink || Pipewire.defaultAudioSink
    readonly property var selectedSource: Pipewire.preferredDefaultAudioSource || Pipewire.defaultAudioSource
    readonly property var outputDevices: audioNodes
        .filter(n => n.isSink && !n.isStream
                     && !root.isEchoCancelInternal(n)
                     && (root.isDeviceAvailable(n)
                         || (root.selectedSink && root.selectedSink.id === n.id)))
        .slice().sort((a, b) => (a.nickname || a.description || a.name || "")
                               .localeCompare(b.nickname || b.description || b.name || ""))
    readonly property var inputDevices: audioNodes
        .filter(n => !n.isSink && !n.isStream
                     && (root.isDeviceAvailable(n)
                         || (root.selectedSource && root.selectedSource.id === n.id)))
        .slice().sort((a, b) => (a.nickname || a.description || a.name || "")
                               .localeCompare(b.nickname || b.description || b.name || ""))
    readonly property var appStreams: audioNodes
        .filter(n => n.isStream && !root.isEchoCancelStream(n))
    readonly property var wifiDevice: {
        const devices = Networking.devices.values || []
        return devices.find(d => d.type === DeviceType.Wifi) || null
    }
    readonly property var wifiNetworks: {
        if (!wifiDevice || !wifiDevice.networks) return []
        const nets = wifiDevice.networks.values || []
        return nets.filter(n => n.name && n.name.length > 0)
                   .slice()
                   .sort((a, b) => {
                       if (a.connected !== b.connected) return a.connected ? -1 : 1
                       return (b.signalStrength || 0) - (a.signalStrength || 0)
                   })
    }
    readonly property string connectedWifiLabel: {
        const n = wifiNetworks.find(x => x.connected)
        return n ? n.name : "Disconnected"
    }
    readonly property var wiredDevices: {
        const devices = Networking.devices.values || []
        return devices.filter(d => d.type === DeviceType.Wired)
    }
    readonly property var wiredDevice: {
        const devices = root.wiredDevices
        return devices.find(d => d.connected)
            || devices.find(d => d.hasLink)
            || devices[0] || null
    }
    readonly property var btAdapter: Bluetooth.defaultAdapter
    readonly property var btDevices: {
        if (!btAdapter || !btAdapter.devices) return []
        const vals = btAdapter.devices.values || []
        return vals
            .filter(d => !d.blocked && (d.name || d.deviceName || d.paired || d.connected))
            .slice()
            .sort((a, b) => {
                if (a.connected !== b.connected) return a.connected ? -1 : 1
                if (a.paired !== b.paired) return a.paired ? -1 : 1
                return root.btDeviceName(a).localeCompare(root.btDeviceName(b))
            })
    }
    readonly property string btAdapterLabel: {
        if (!btAdapter) return "No adapter"
        return btAdapter.enabled ? (btAdapter.name || "On") : "Off"
    }
    readonly property var mprisPlayers: {
        const players = Mpris.players.values || []
        return players.slice()
    }
    readonly property var mprisPlayer: {
        const players = root.mprisPlayers
        if (root.mediaPlayerId) {
            const selected = players.find(p => p.dbusName === root.mediaPlayerId)
            if (selected) return selected
        }
        return players.find(p => p.isPlaying) || players[0] || null
    }
    readonly property real mprisLength: {
        const p = root.mprisPlayer
        return p && p.length > 0 ? p.length : 0
    }
    readonly property bool mediaPlaying:
        root.mprisPlayer ? root.mprisPlayer.isPlaying : false
    readonly property string mediaTrackKey: {
        const p = root.mprisPlayer
        if (!p) return ""
        return (p.dbusName || "") + "|" + (p.trackTitle || "") + "|"
               + (p.trackArtist || "") + "|" + (p.trackAlbum || "") + "|"
               + (p.trackArtUrl || "")
    }
    readonly property real mediaDisplayPosition:
        root.mediaSeeking ? root.mediaSeekPreview : root.mediaPosition
    readonly property real mediaSeekFraction:
        root.mprisLength > 0
        ? Math.max(0, Math.min(1, root.mediaDisplayPosition / root.mprisLength))
        : 0
    readonly property var activeBtPrompt: {
        const p = root.btPrompt
        if (!p) return null
        if (root.btPromptDismissedId !== "" && p.id === root.btPromptDismissedId)
            return null
        return p
    }
    readonly property string btRequestPath:
        Quickshell.env("XDG_RUNTIME_DIR") + "/quickshell-bt-agent/request.json"
    readonly property string btResponsePath:
        Quickshell.env("XDG_RUNTIME_DIR") + "/quickshell-bt-agent/response.json"
    readonly property string currentWallpaperPath:
        wallpaperList.length > 0 && wallpaperIndex >= 0 && wallpaperIndex < wallpaperList.length
        ? wallpaperList[wallpaperIndex] : ""
    readonly property bool protonVpnAvailable:
        root.protonVpnStatus !== "unavailable"
    readonly property var customVpnConnections: {
        const list = root.vpnConnections
        if (!root.protonVpnAvailable) return list
        return list.filter(c => !c.name.toLowerCase().startsWith("protonvpn"))
    }
    readonly property bool vpnActive:
        root.protonVpnStatus === "connected"
        || root.vpnConnections.some(c => c.active)
    readonly property bool vpnConnecting:
        root.protonVpnStatus === "connecting"
    readonly property int wallpaperPreviewFillMode:
        wallpaperFitMode === "fit" ? Image.PreserveAspectFit
        : wallpaperFitMode === "stretch" ? Image.Stretch
        : wallpaperFitMode === "tile" ? Image.Tile
        : Image.PreserveAspectCrop

    PwObjectTracker {
        objects: root.audioNodes
    }

    FileView {
        id: btRequestFile
        path: root.btRequestPath
        watchChanges: true
        blockLoading: true
        printErrors: false
        onTextChanged: root.parseBtPrompt(btRequestFile.text())
        onLoaded: root.parseBtPrompt(btRequestFile.text())
        onFileChanged: reload()
    }

    FileView {
        id: btResponseFile
        path: root.btResponsePath
        blockLoading: true
        printErrors: false
    }

    Timer {
        interval: 500
        repeat: true
        running: !btRequestFile.loaded
        onTriggered: {
            btRequestFile.path = ""
            btRequestFile.path = root.btRequestPath
        }
    }

    Timer {
        id: promptFocusTimer
        interval: 80
        repeat: false
        onTriggered: {
            if (btPromptInput.visible)
                btPromptInput.forceActiveFocus()
        }
    }

    Process {
        id: audioPortsRead
        command: ["/usr/sbin/pactl", "list", "cards"]
        stdout: StdioCollector {
            id: audioPortsOut
            waitForEnd: true
            onStreamFinished: root.parseAudioPortsOutput(audioPortsOut.text)
        }
    }

    Process {
        id: audioModulesRead
        command: ["pactl", "list", "modules"]
        stdout: StdioCollector {
            id: audioModulesOut
            waitForEnd: true
            onStreamFinished: root.parseAudioModules(audioModulesOut.text)
        }
    }

    Process {
        id: cardProfileSet
        command: ["pactl", "set-card-profile", "", ""]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                audioPortsRead.running = true
                audioModulesRead.running = true
            }
        }
    }

    Process {
        id: audioEchoLoad
        command: [
            "pactl", "load-module", "module-echo-cancel",
            "source_name=qs_echo_cancel_source",
            "sink_name=qs_echo_cancel_sink",
            "aec_method=webrtc",
            "use_master_format=1"
        ]
        stdout: StdioCollector {
            id: audioEchoLoadOut
            waitForEnd: true
            onStreamFinished: {
                const id = audioEchoLoadOut.text.trim()
                if (id.length > 0) {
                    root.echoCancelModuleId = id
                    root.echoCancelLoaded = true
                } else {
                    root.echoCancelLoaded = false
                    root.echoCancelSelectPending = false
                }
                audioModulesRead.running = true
                audioPortsRead.running = true
            }
        }
    }

    Process {
        id: audioEchoUnload
        command: ["pactl", "unload-module", "0"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                audioModulesRead.running = true
                audioPortsRead.running = true
            }
        }
    }

    Timer {
        interval: 2000
        running: root.open
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            audioPortsRead.running = true
            audioModulesRead.running = true
        }
    }

    onAudioNodesChanged: root.updateEchoCancelNode()

    Timer {
        id: mediaPositionTimer
        interval: 500
        repeat: true
        running: root.open && root.mprisPlayer !== null
        onTriggered: root.refreshMediaPosition()
    }

    onMprisPlayersChanged: {
        if (root.mediaPlayerId
                && !root.mprisPlayers.some(p => p.dbusName === root.mediaPlayerId))
            root.mediaPlayerId = ""
    }

    onMprisPlayerChanged: {
        root.mediaSeeking = false
        root.syncMediaFromPlayer()
    }

    onMediaTrackKeyChanged: root.syncMediaFromPlayer()

    onMediaPlayingChanged: {
        const now = Date.now()
        if (root.mediaPlaying) {
            root.mediaAnchorTime = now
            root.mediaAnchorPlaying = true
        } else {
            root.mediaAnchorPos = root.mediaAnchorCurrent()
            root.mediaAnchorTime = now
            root.mediaAnchorPlaying = false
        }
        root.refreshMediaPosition()
    }


    Process {
        id: brightnessRead
        command: ["sh", "-c", "b=$(cat /sys/class/backlight/*/brightness 2>/dev/null); m=$(cat /sys/class/backlight/*/max_brightness 2>/dev/null); [ -n \"$b\" ] && [ -n \"$m\" ] && echo $((b * 100 / m)) || echo 0"]
        stdout: StdioCollector {
            id: brightnessOut
            waitForEnd: true
            onStreamFinished: {
                const n = parseInt(brightnessOut.text.trim())
                if (!isNaN(n)) root.brightness = Math.max(0, Math.min(100, n))
            }
        }
    }

    Process {
        id: brightnessSet
    }

    Process {
        id: wifiRescan
        command: ["nmcli", "device", "wifi", "rescan"]
    }

    Process {
        id: vpnList
        command: ["nmcli", "-t", "-f", "NAME,UUID,TYPE,ACTIVE", "connection", "show"]
        stdout: StdioCollector {
            id: vpnListOut
            waitForEnd: true
            onStreamFinished: root.parseVpnList(vpnListOut.text)
        }
    }

    Process {
        id: vpnStatus
        command: [Quickshell.env("HOME") + "/.local/bin/qs-protonvpn", "status"]
        stdout: StdioCollector {
            id: vpnStatusOut
            waitForEnd: true
            onStreamFinished: {
                const value = vpnStatusOut.text.trim()
                root.protonVpnStatus = value.length > 0 ? value : "unavailable"
            }
        }
    }

    Process {
        id: vpnToggle
        command: [Quickshell.env("HOME") + "/.local/bin/qs-protonvpn", "toggle"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                const err = vpnToggleErr.text.trim()
                root.vpnBusy = false
                root.vpnError = err !== "" ? err.split("\n")[0] : ""
                vpnStatus.running = true
                vpnList.running = true
            }
        }
        stderr: StdioCollector {
            id: vpnToggleErr
            waitForEnd: true
        }
    }

    Process {
        id: vpnAction
        command: ["nmcli"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                const err = vpnActionErr.text.trim()
                root.vpnBusy = false
                root.vpnError = err !== "" ? err.split("\n")[0] : ""
                vpnList.running = true
                vpnStatus.running = true
            }
        }
        stderr: StdioCollector {
            id: vpnActionErr
            waitForEnd: true
        }
    }

    Timer {
        interval: 3000
        running: root.open && root.page === "network"
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            vpnList.running = true
            vpnStatus.running = true
        }
    }

    function devicePortKey(node) {
        const profileName = (node.properties || {})["device.profile.name"] || ""
        const m = profileName.match(/:\s*([^:]+):\s*(?:sink|source)$/)
        if (m) return m[1].replace(/\s+/g, "").toLowerCase()
        return (node.nickname || node.description || node.name || "")
            .replace(/\s+/g, "").toLowerCase()
    }

    function isEchoCancelInternal(node) {
        const p = node.properties || {}
        const name = p["node.name"] || node.name || ""
        return name === "qs_echo_cancel_sink"
            || name === "qs_echo_cancel_sink.monitor"
    }

    function isEchoCancelStream(node) {
        const p = node.properties || {}
        const name = p["node.name"] || node.name || ""
        const media = p["media.name"] || ""
        return name.indexOf("echo-cancel") >= 0
            || media.indexOf("Echo-Cancel") >= 0
    }

    function isDeviceAvailable(node) {
        const status = root.portAvailability[root.devicePortKey(node)]
        return status === undefined || status !== "not available"
    }

    function parsePortAvailability(text) {
        const map = {}
        const lines = text.split("\n")
        for (let i = 0; i < lines.length; i++) {
            const m = lines[i].match(/^\s*\[(?:Out|In)\]\s+([^:]+):.*?(not available|availability unknown|available)\)\s*$/)
            if (m) {
                map[m[1].replace(/\s+/g, "").toLowerCase()] = m[2]
            }
        }
        root.portAvailability = map
    }

    function parseAudioPortsOutput(text) {
        root.parsePortAvailability(text)
        root.parseAudioCards(text)
    }

    function parseAudioCards(text) {
        const cards = []
        let card = null
        let section = ""
        const lines = text.split("\n")
        for (let i = 0; i < lines.length; i++) {
            const line = lines[i]
            let m
            if ((m = line.match(/^Card #(\d+)/))) {
                if (card) cards.push(card)
                card = {
                    id: m[1],
                    name: "",
                    description: "",
                    activeProfile: "",
                    profiles: []
                }
                section = ""
                continue
            }
            if (!card) continue
            if ((m = line.match(/^\tName:\s*(.+?)\s*$/))) {
                card.name = m[1]
                continue
            }
            if ((m = line.match(/^\t\tdevice\.description = "(.+)"\s*$/))) {
                card.description = m[1]
                continue
            }
            if (/^\tProfiles:\s*$/.test(line)) {
                section = "profiles"
                continue
            }
            if ((m = line.match(/^\tActive Profile:\s*(.*?)\s*$/))) {
                card.activeProfile = m[1]
                section = ""
                continue
            }
            if (/^\tPorts:\s*$/.test(line)) {
                section = "ports"
                continue
            }
            if (/^\t[A-Z][A-Za-z0-9 ()-]*:\s*$/.test(line)) {
                section = ""
                continue
            }
            if (section === "profiles"
                    && (m = line.match(/^\t\t([^:]+):\s*(.*)$/))) {
                const id = m[1].trim()
                const available = /available:\s*yes/i.test(m[2])
                let desc = m[2].replace(/\s*\(sinks:.*$/, "").trim()
                card.profiles.push({
                    id: id,
                    description: desc,
                    available: available
                })
            }
        }
        if (card) cards.push(card)
        for (const c of cards) {
            if (!c.description) c.description = c.name
            for (const p of c.profiles)
                p.active = (p.id === c.activeProfile)
        }
        root.audioCards = cards
    }

    function parseAudioModules(text) {
        let modId = ""
        let modName = ""
        let modArg = ""
        let echoId = ""
        function finish() {
            if (modName === "module-echo-cancel"
                    && modArg.indexOf("source_name=qs_echo_cancel_source") >= 0)
                echoId = modId
        }
        const lines = text.split("\n")
        for (let i = 0; i < lines.length; i++) {
            const line = lines[i]
            let m
            if ((m = line.match(/^Module #(\d+)/))) {
                finish()
                modId = m[1]
                modName = ""
                modArg = ""
            } else if ((m = line.match(/^\tName:\s*(.+?)\s*$/))) {
                modName = m[1]
            } else if ((m = line.match(/^\tArgument:\s*(.*?)\s*$/))) {
                modArg = m[1]
            }
        }
        finish()
        const wasLoaded = root.echoCancelLoaded
        root.echoCancelLoaded = echoId !== ""
        root.echoCancelModuleId = echoId
        if (root.echoCancelLoaded && !wasLoaded)
            root.echoCancelSelectPending = true
        if (!root.echoCancelLoaded)
            root.echoCancelSelectPending = false
        root.updateEchoCancelNode()
    }

    function updateEchoCancelNode() {
        const node = root.audioNodes.find(n => !n.isSink && !n.isStream
            && (((n.properties || {})["node.name"] === "qs_echo_cancel_source")
                || n.name === "qs_echo_cancel_source"))
        root.echoCancelNode = node || null
        if (root.echoCancelLoaded && root.echoCancelSelectPending
                && root.echoCancelNode) {
            root.echoCancelSelectPending = false
            if (!root.sourceBeforeEcho)
                root.sourceBeforeEcho = root.selectedSource
            Pipewire.preferredDefaultAudioSource = root.echoCancelNode
        }
    }

    function profileShortName(name) {
        if (!name) return "--"
        const i = name.indexOf(" (")
        return i > 0 ? name.substring(0, i) : name
    }

    function setCardProfile(cardName, profileId) {
        if (!cardName || !profileId) return
        root.audioCards = root.audioCards.map(c => {
            if (c.name !== cardName) return c
            return {
                id: c.id,
                name: c.name,
                description: c.description,
                activeProfile: profileId,
                profiles: c.profiles.map(p => ({
                    id: p.id,
                    description: p.description,
                    available: p.available,
                    active: p.id === profileId
                }))
            }
        })
        cardProfileSet.command = ["pactl", "set-card-profile", cardName, profileId]
        cardProfileSet.running = true
    }

    function toggleEchoCancel() {
        if (root.echoCancelLoaded || root.echoCancelModuleId !== "") {
            const id = root.echoCancelModuleId
            root.echoCancelLoaded = false
            root.echoCancelModuleId = ""
            root.echoCancelSelectPending = false
            if (id !== "") {
                audioEchoUnload.command = ["pactl", "unload-module", id]
                audioEchoUnload.running = true
            }
            const prev = root.sourceBeforeEcho
            root.sourceBeforeEcho = null
            if (prev && root.inputDevices.some(n => n.id === prev.id))
                Pipewire.preferredDefaultAudioSource = prev
        } else {
            root.sourceBeforeEcho = root.selectedSource
            root.echoCancelSelectPending = true
            audioEchoLoad.running = true
        }
    }

    function splitNmcliLine(line) {
        const parts = []
        let cur = ""
        let escaped = false
        for (let i = 0; i < line.length; i++) {
            const ch = line.charAt(i)
            if (escaped) {
                cur += ch
                escaped = false
            } else if (ch === "\\") {
                escaped = true
            } else if (ch === ":") {
                parts.push(cur)
                cur = ""
            } else {
                cur += ch
            }
        }
        parts.push(cur)
        return parts
    }

    function parseVpnList(text) {
        const list = []
        const lines = text.split("\n")
        for (let i = 0; i < lines.length; i++) {
            if (!lines[i]) continue
            const parts = splitNmcliLine(lines[i])
            if (parts.length < 4) continue
            if (parts[2] !== "vpn") continue
            list.push({
                name: parts[0],
                uuid: parts[1],
                active: parts[3] === "yes"
            })
        }
        list.sort((a, b) => {
            if (a.active !== b.active) return a.active ? -1 : 1
            return a.name.localeCompare(b.name)
        })
        root.vpnConnections = list
    }

    function toggleVpn(conn) {
        if (!conn || root.vpnBusy) return
        root.vpnBusy = true
        root.vpnError = ""
        vpnAction.command = [
            "nmcli", "connection", conn.active ? "down" : "up",
            "uuid", conn.uuid
        ]
        vpnAction.running = true
    }

    function toggleProtonVpn() {
        if (root.vpnBusy || !root.protonVpnAvailable) return
        root.vpnBusy = true
        root.vpnError = ""
        vpnToggle.running = true
    }

    function formatLinkSpeed(mbps) {
        if (!mbps || mbps <= 0) return "--"
        if (mbps >= 1000) {
            const g = Math.round(mbps / 100) / 10
            return g + " Gbps"
        }
        return mbps + " Mbps"
    }

    function mprisArtistAlbum(player) {
        if (!player) return ""
        const parts = []
        if (player.trackArtist) parts.push(player.trackArtist)
        if (player.trackAlbum) parts.push(player.trackAlbum)
        return parts.join(" · ")
    }

    function formatTime(seconds) {
        const total = Math.max(0, Math.floor(seconds || 0))
        const h = Math.floor(total / 3600)
        const m = Math.floor((total % 3600) / 60)
        const sec = total % 60
        const ss = sec < 10 ? "0" + sec : String(sec)
        if (h > 0) {
            const mm = m < 10 ? "0" + m : String(m)
            return h + ":" + mm + ":" + ss
        }
        return m + ":" + ss
    }

    function mediaPlayerKey(player) {
        if (!player) return ""
        return player.dbusName || player.uniqueId || ""
    }

    function mediaAnchorCurrent() {
        let pos = root.mediaAnchorPos
        if (root.mediaAnchorPlaying)
            pos += (Date.now() - root.mediaAnchorTime) / 1000.0
        const len = root.mprisLength
        if (len > 0) pos = Math.min(len, pos)
        return Math.max(0, pos)
    }

    function refreshMediaPosition() {
        if (root.mediaSeeking) return
        root.mediaPosition = root.mediaAnchorCurrent()
    }

    function syncMediaFromPlayer() {
        const p = root.mprisPlayer
        root.mediaAnchorPos = p ? Math.max(0, p.position || 0) : 0
        root.mediaAnchorTime = Date.now()
        root.mediaAnchorPlaying = p ? p.isPlaying : false
        root.mediaPosition = root.mediaAnchorPos
    }

    function seekSecondsAt(x) {
        const width = Math.max(1, seekRow.width)
        const frac = Math.max(0, Math.min(1, x / width))
        return frac * root.mprisLength
    }

    function seekMediaTo(seconds) {
        const p = root.mprisPlayer
        if (!p) return
        const len = root.mprisLength
        let target = Math.max(0, seconds)
        if (len > 0) target = Math.min(len, target)
        if (p.positionSupported) p.position = target
        else if (p.canSeek) p.seek(target - root.mediaAnchorCurrent())
        root.mediaAnchorPos = target
        root.mediaAnchorTime = Date.now()
        root.mediaAnchorPlaying = p.isPlaying
        root.mediaPosition = target
    }

    function setMediaVolume(volume) {
        const p = root.mprisPlayer
        if (!p || !p.volumeSupported) return
        p.volume = Math.max(0, Math.min(1, volume))
    }

    function mediaVolumeAt(x) {
        const width = Math.max(1, mediaVolTrack.width)
        return Math.max(0, Math.min(1, x / width))
    }

    function cycleLoop() {
        const p = root.mprisPlayer
        if (!p || !p.loopSupported) return
        const state = p.loopState
        p.loopState = state === 0 ? 1 : state === 1 ? 2 : 0
    }

    function formatDuration(seconds) {
        const total = Math.max(0, Math.round(seconds))
        const h = Math.floor(total / 3600)
        const m = Math.round((total % 3600) / 60)
        return h > 0 ? h + "h " + m + "m" : m + "m"
    }

    function batterySummary() {
        const d = UPower.displayDevice
        if (!d) return ""
        const parts = []
        if (d.state === UPowerDeviceState.Charging) {
            parts.push("Charging")
            if (d.timeToFull > 0) parts.push(root.formatDuration(d.timeToFull) + " to full")
        } else if (d.state === UPowerDeviceState.Discharging) {
            parts.push("On battery")
            if (d.timeToEmpty > 0) parts.push(root.formatDuration(d.timeToEmpty) + " remaining")
        } else if (d.state === UPowerDeviceState.FullyCharged) {
            parts.push("Fully charged")
        } else if (d.state === UPowerDeviceState.PendingCharge) {
            parts.push("Pending charge")
        } else {
            parts.push("Battery")
        }
        if (d.healthSupported) parts.push("Health " + Math.round(d.healthPercentage) + "%")
        return parts.join(" · ")
    }

    function parseBtPrompt(text) {
        if (!text || !text.trim()) {
            root.btPrompt = null
            return
        }
        try {
            const data = JSON.parse(text)
            if (!data || !data.id || !data.kind) {
                root.btPrompt = null
                return
            }
            if (root.btPromptDismissedId !== ""
                    && data.id === root.btPromptDismissedId) {
                root.btPrompt = null
                return
            }
            const isNew = !root.btPrompt || root.btPrompt.id !== data.id
            root.btPrompt = data
            if (isNew) {
                root.btPromptInput = ""
                root.btPromptError = ""
                if (!root.open)
                    root.bluetoothPromptRequested()
                if (data.kind === "passkey" || data.kind === "pincode")
                    promptFocusTimer.restart()
            }
        } catch (e) {
            root.btPrompt = null
        }
    }

    function btPromptNeedsInput(p) {
        return !!p && (p.kind === "passkey" || p.kind === "pincode")
    }

    function btPromptIsDisplay(p) {
        return !!p && (p.kind === "display-passkey" || p.kind === "display-pin")
    }

    function btPromptTitle(p) {
        if (!p) return ""
        const name = p.device || "Bluetooth device"
        if (p.kind === "confirm") {
            const code = p.passkey !== undefined && p.passkey !== null
                    ? String(p.passkey).padStart(6, "0") : "?"
            return "Confirm passkey " + code + " for " + name + "?"
        }
        if (p.kind === "passkey")
            return "Enter the passkey shown on " + name
        if (p.kind === "pincode")
            return "Enter the PIN for " + name
        if (p.kind === "display-passkey")
            return "Enter this passkey on " + name
        if (p.kind === "display-pin")
            return "Enter this PIN on " + name
        if (p.kind === "authorize")
            return "Allow " + name + " to pair?"
        if (p.kind === "authorize-service") {
            return "Allow " + name + " to connect"
                   + (p.uuid ? " (" + p.uuid + ")" : "") + "?"
        }
        return "Bluetooth request from " + name
    }

    function btPromptCode(p) {
        if (!p) return ""
        if (p.kind === "display-pin")
            return p.pin || ""
        if (p.kind === "display-passkey") {
            const code = p.passkey !== undefined && p.passkey !== null
                    ? String(p.passkey).padStart(6, "0") : "------"
            if (p.entered && p.entered > 0)
                return code + "  (" + p.entered + "/6)"
            return code
        }
        return ""
    }

    function respondBtPrompt(accept) {
        const p = root.activeBtPrompt
        if (!p) return
        let value = null
        if (accept && root.btPromptNeedsInput(p)) {
            const v = root.btPromptInput.trim()
            if (v.length === 0) {
                root.btPromptError = p.kind === "passkey"
                        ? "Enter the passkey" : "Enter the PIN"
                return
            }
            if (p.kind === "passkey" && !/^[0-9]+$/.test(v)) {
                root.btPromptError = "Passkey must be numeric"
                return
            }
            value = v
        }
        btResponseFile.setText(JSON.stringify({
            id: p.id,
            accept: accept,
            value: value
        }))
        root.btPromptDismissedId = p.id
        root.btPrompt = null
        root.btPromptInput = ""
        root.btPromptError = ""
    }

    function btDeviceName(device) {
        return device.name || device.deviceName || device.address || "Unknown device"
    }

    function btDeviceStatus(device) {
        if (device.pairing) return "Pairing…"
        if (device.state === BluetoothDeviceState.Connecting) return "Connecting…"
        if (device.connected) {
            return device.batteryAvailable
                ? "Connected · " + Math.round(device.battery * 100) + "%"
                : "Connected"
        }
        if (device.state === BluetoothDeviceState.Disconnecting) return "Disconnecting…"
        if (device.paired) return "Paired"
        return "Available"
    }

    function powerActionLabel(action) {
        if (action === "suspend") return "suspend the system"
        if (action === "logout") return "log out"
        if (action === "reboot") return "reboot the system"
        if (action === "shutdown") return "shut down the system"
        return action
    }

    function requestPowerAction(action) {
        if (action === "lock") {
            root.closeRequested()
            root.lockRequested()
        } else {
            root.pendingPowerAction = action
        }
    }

    function confirmPowerAction() {
        const action = root.pendingPowerAction
        root.pendingPowerAction = ""
        if (!action) return
        root.closeRequested()
        if (action === "logout") Quickshell.execDetached(["niri", "msg", "action", "quit"])
        else if (action === "suspend") Quickshell.execDetached(["systemctl", "suspend"])
        else if (action === "reboot") Quickshell.execDetached(["systemctl", "reboot"])
        else if (action === "shutdown") Quickshell.execDetached(["systemctl", "poweroff"])
    }

    function baseName(path) {
        if (!path) return ""
        const i = path.lastIndexOf("/")
        return i >= 0 ? path.slice(i + 1) : path
    }

    function deviceLabel(node) {
        if (!node) return "No device"
        return node.nickname || node.description || node.name || ("Device " + node.id)
    }

    function streamLabel(node) {
        const p = node.properties || {}
        return p["application.name"] || p["media.name"]
            || p["node.description"] || node.description || node.name || "Audio stream"
    }

    function streamIsInput(node) {
        return node.isStream && !node.isSink
    }

    function setBrightness(v) {
        const pct = Math.max(0, Math.min(100, Math.round(v)))
        root.brightness = pct
        brightnessSet.command = ["brightnessctl", "set", pct + "%"]
        brightnessSet.running = true
    }

    Timer {
        interval: 4000
        running: root.open
        repeat: true
        triggeredOnStart: true
        onTriggered: brightnessRead.running = true
    }

    function goPage(name) {
        root.page = name
        root.pendingPowerAction = ""
        root.pendingForgetNetwork = null
        root.mediaSeeking = false
        scrollView.contentY = 0
        if (name === "audio") {
            root.showOutputDevices = true
            root.showInputDevices = true
        } else if (name === "network") {
            root.showWifiNetworks = true
            if (Networking.wifiEnabled && wifiDevice)
                wifiDevice.scannerEnabled = true
        } else if (name === "bluetooth") {
            root.showBluetoothDevices = true
        }
    }

    onOpenChanged: {
        if (open) {
            screenRoot.forceActiveFocus()
            root.page = "main"
            root.pendingPowerAction = ""
            root.pendingForgetNetwork = null
            root.mediaSeeking = false
            root.promptNetwork = null
            root.pskText = ""
            root.networkError = ""
            brightnessRead.running = true
            root.refreshMediaPosition()
            if (Networking.wifiEnabled && wifiDevice)
                wifiDevice.scannerEnabled = true
        }
    }

    Item {
        id: screenRoot
        anchors.fill: parent
        focus: true

        Keys.onEscapePressed: {
            if (root.activeBtPrompt !== null)
                root.respondBtPrompt(false)
            else
                root.closeRequested()
        }

        // Clicking outside the control-center panel closes it.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            hoverEnabled: false
            onClicked: {
                if (root.activeBtPrompt === null)
                    root.closeRequested()
            }
        }

        Rectangle {
            id: panel
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: 4
            anchors.rightMargin: 8
            width: 380
            height: Math.min(content.implicitHeight + 28, 760)
            radius: 14
            color: Theme.bgPanel
            border.width: 1
            border.color: Theme.border

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onWheel: wheel => wheel.accepted = true
            }

            Flickable {
                id: scrollView
                anchors.fill: parent
                anchors.margins: 14
                clip: true
                contentWidth: width
                contentHeight: content.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.VerticalFlick

                ScrollBar.vertical: ScrollBar {
                    policy: ScrollBar.AsNeeded
                    width: 6
                    contentItem: Rectangle {
                        implicitWidth: 6
                        radius: 3
                        color: Theme.surfaceHover
                    }
                    background: Item {}
                }

                Column {
                    id: content
                    width: scrollView.width - 8
                    spacing: 12

                // Bluetooth pairing prompt
        Rectangle {
            visible: root.activeBtPrompt !== null
            width: parent.width
            height: btPromptColumn.implicitHeight + 20
            radius: 10
            color: Theme.surface
            border.width: 1
            border.color: Theme.blue

            Column {
                id: btPromptColumn
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 10
                spacing: 8

                Text {
                    text: "Bluetooth pairing"
                    color: Theme.blue
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                }

                Text {
                    width: parent.width
                    text: root.btPromptTitle(root.activeBtPrompt)
                    color: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    wrapMode: Text.Wrap
                }

                Text {
                    visible: root.btPromptIsDisplay(root.activeBtPrompt)
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: root.btPromptCode(root.activeBtPrompt)
                    color: Theme.cyan
                    font.family: Theme.monoFamily
                    font.pixelSize: 22
                    font.weight: Font.Bold
                }

                Rectangle {
                    visible: root.btPromptNeedsInput(root.activeBtPrompt)
                    width: parent.width
                    height: 32
                    radius: 6
                    color: Theme.bg
                    border.width: 1
                    border.color: btPromptInput.activeFocus
                                  ? Theme.blue : Theme.surfaceAlt

                    TextInput {
                        id: btPromptInput
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        verticalAlignment: TextInput.AlignVCenter
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        maximumLength: root.activeBtPrompt
                                       && root.activeBtPrompt.kind === "passkey"
                                       ? 6 : 16
                        text: root.btPromptInput
                        onTextChanged: root.btPromptInput = text
                        onAccepted: root.respondBtPrompt(true)
                    }
                }

                Text {
                    visible: root.btPromptError !== ""
                    text: root.btPromptError
                    color: Theme.red
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                }

                RowLayout {
                    width: parent.width
                    spacing: 6

                    Item { Layout.fillWidth: true; height: 1 }

                    Rectangle {
                        width: 62
                        height: 28
                        radius: 6
                        color: btCancelArea.containsMouse
                               ? Theme.surfaceHover : Theme.surfaceAlt

                        Text {
                            anchors.centerIn: parent
                            text: root.btPromptIsDisplay(root.activeBtPrompt)
                                  ? "Dismiss" : "Cancel"
                            color: Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                        }

                        MouseArea {
                            id: btCancelArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: root.respondBtPrompt(false)
                        }
                    }

                    Rectangle {
                        visible: !root.btPromptIsDisplay(root.activeBtPrompt)
                        width: 68
                        height: 28
                        radius: 6
                        color: btConfirmArea.containsMouse ? Theme.cyan : Theme.blue

                        Text {
                            anchors.centerIn: parent
                            text: root.activeBtPrompt
                                  && root.activeBtPrompt.kind === "authorize-service"
                                  ? "Allow" : "Confirm"
                            color: Theme.bg
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                        }

                        MouseArea {
                            id: btConfirmArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: root.respondBtPrompt(true)
                        }
                    }
                }
            }
        }

        // Header
        Item {
            width: parent.width
            height: 24

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6

                Rectangle {
                    visible: root.page !== "main"
                    width: 24
                    height: 24
                    radius: 6
                    color: backArea.containsMouse ? Theme.surfaceHover : "transparent"

                    Text {
                        anchors.centerIn: parent
                        text: "‹"
                        color: Theme.cyan
                        font.family: Theme.fontFamily
                        font.pixelSize: 22
                    }

                    MouseArea {
                        id: backArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: root.goPage("main")
                    }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.pageTitle
                    color: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                }
            }

            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4

                Item {
                    visible: root.page !== "power"
                    width: 24
                    height: 24

                    Rectangle {
                        anchors.fill: parent
                        radius: 6
                        color: powerBtnArea.containsMouse ? Theme.red : "transparent"

                        Text {
                            anchors.centerIn: parent
                            anchors.verticalCenterOffset: -1
                            text: ""
                            color: powerBtnArea.containsMouse ? Theme.bg : Theme.subtext
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                        }
                    }

                    MouseArea {
                        id: powerBtnArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: root.goPage("power")
                    }
                }

                Item {
                    width: 24
                    height: 24

                    Rectangle {
                        anchors.fill: parent
                        radius: 6
                        color: closeBtn.containsMouse ? Theme.surfaceHover : "transparent"
                        Text {
                            anchors.centerIn: parent
                            anchors.verticalCenterOffset: -1
                            text: "✕"
                            color: Theme.subtext
                            font.pixelSize: 12
                        }
                    }

                    MouseArea {
                        id: closeBtn
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: root.closeRequested()
                    }
                }
            }
        }

        // Power / session page
        Column {
            visible: root.page === "power"
            width: parent.width
            spacing: 8

            Rectangle {
                visible: root.pendingPowerAction !== ""
                width: parent.width
                height: confirmContent.implicitHeight + 20
                radius: 9
                color: Theme.surface
                border.width: 1
                border.color: Theme.red

                Column {
                    id: confirmContent
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 10
                    spacing: 10

                    Text {
                        width: parent.width
                        text: "Are you sure you want to "
                              + root.powerActionLabel(root.pendingPowerAction) + "?"
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        wrapMode: Text.Wrap
                    }

                    RowLayout {
                        width: parent.width
                        spacing: 6

                        Item { Layout.fillWidth: true; height: 1 }

                        Rectangle {
                            width: 70
                            height: 30
                            radius: 7
                            color: powerCancelArea.containsMouse ? Theme.surfaceHover : Theme.surfaceAlt

                            Text {
                                anchors.centerIn: parent
                                text: "Cancel"
                                color: Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                            }

                            MouseArea {
                                id: powerCancelArea
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: root.pendingPowerAction = ""
                            }
                        }

                        Rectangle {
                            width: 82
                            height: 30
                            radius: 7
                            color: powerConfirmArea.containsMouse ? Theme.red : Theme.surfaceAlt

                            Text {
                                anchors.centerIn: parent
                                text: "Confirm"
                                color: powerConfirmArea.containsMouse ? Theme.bg : Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                            }

                            MouseArea {
                                id: powerConfirmArea
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: root.confirmPowerAction()
                            }
                        }
                    }
                }
            }

            Column {
                visible: root.pendingPowerAction === ""
                width: parent.width
                spacing: 4

                Repeater {
                    model: [
                        { action: "lock", label: "Lock Screen", icon: "", color: Theme.subtext },
                        { action: "suspend", label: "Suspend", icon: "", color: Theme.yellow },
                        { action: "logout", label: "Log Out", icon: "", color: Theme.subtext },
                        { action: "reboot", label: "Reboot", icon: "", color: Theme.yellow },
                        { action: "shutdown", label: "Shut Down", icon: "", color: Theme.red }
                    ]

                    Rectangle {
                        id: powerRow
                        required property var modelData
                        width: parent.width
                        height: 36
                        radius: 7
                        color: powerRowArea.containsMouse ? Theme.surfaceHover : Theme.surface

                        Row {
                            anchors.centerIn: parent
                            spacing: 8

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: powerRow.modelData.icon
                                color: powerRow.modelData.color
                                font.family: Theme.fontFamily
                                font.pixelSize: 14
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: powerRow.modelData.label
                                color: Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                            }
                        }

                        MouseArea {
                            id: powerRowArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: root.requestPowerAction(powerRow.modelData.action)
                        }
                    }
                }
            }

            Column {
                visible: root.pendingPowerAction === ""
                width: parent.width
                spacing: 4

                Text {
                    text: "Idle & lock"
                    color: Theme.subtext
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                }

                Text {
                    text: "Screen blank after"
                    color: Theme.subtext
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                }

                Row {
                    id: blankRow
                    width: parent.width
                    spacing: 4

                    Repeater {
                        model: [
                            { seconds: 60, label: "1m" },
                            { seconds: 120, label: "2m" },
                            { seconds: 300, label: "5m" },
                            { seconds: 600, label: "10m" },
                            { seconds: 900, label: "15m" },
                            { seconds: 1800, label: "30m" }
                        ]

                        Rectangle {
                            id: blankBtn
                            required property var modelData
                            readonly property bool selected:
                                root.idleBlankTimeout === blankBtn.modelData.seconds
                            width: (blankRow.width - 20) / 6
                            height: 26
                            radius: 6
                            color: selected ? Theme.blue
                                 : blankBtnArea.containsMouse
                                   ? Theme.surfaceHover : Theme.surface

                            Text {
                                anchors.centerIn: parent
                                text: blankBtn.modelData.label
                                color: blankBtn.selected ? Theme.bg : Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.weight: blankBtn.selected
                                            ? Font.DemiBold : Font.Normal
                            }

                            MouseArea {
                                id: blankBtnArea
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: root.idleBlankTimeoutRequested(
                                    blankBtn.modelData.seconds)
                            }
                        }
                    }
                }

                Text {
                    text: "Lock screen after"
                    color: Theme.subtext
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                }

                Row {
                    id: lockRow
                    width: parent.width
                    spacing: 4

                    Repeater {
                        model: [
                            { seconds: 120, label: "2m" },
                            { seconds: 300, label: "5m" },
                            { seconds: 360, label: "6m" },
                            { seconds: 600, label: "10m" },
                            { seconds: 900, label: "15m" },
                            { seconds: 1800, label: "30m" }
                        ]

                        Rectangle {
                            id: lockBtn
                            required property var modelData
                            readonly property bool selected:
                                root.idleLockTimeout === lockBtn.modelData.seconds
                            width: (lockRow.width - 20) / 6
                            height: 26
                            radius: 6
                            color: selected ? Theme.blue
                                 : lockBtnArea.containsMouse
                                   ? Theme.surfaceHover : Theme.surface

                            Text {
                                anchors.centerIn: parent
                                text: lockBtn.modelData.label
                                color: lockBtn.selected ? Theme.bg : Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.weight: lockBtn.selected
                                            ? Font.DemiBold : Font.Normal
                            }

                            MouseArea {
                                id: lockBtnArea
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: root.idleLockTimeoutRequested(
                                    lockBtn.modelData.seconds)
                            }
                        }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 32
                    radius: 7
                    color: suspendLockArea.containsMouse
                           ? Theme.surfaceHover : Theme.surface

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 6

                        Text {
                            Layout.fillWidth: true
                            text: "Lock on suspend"
                            color: Theme.subtext
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                        }

                        Text {
                            text: root.lockOnSuspend ? "On" : "Off"
                            color: root.lockOnSuspend ? Theme.green : Theme.muted
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                        }
                    }

                    MouseArea {
                        id: suspendLockArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: root.lockOnSuspendToggled()
                    }
                }
            }

            Column {
                visible: root.pendingPowerAction === ""
                width: parent.width
                spacing: 4

                Text {
                    text: "Appearance"
                    color: Theme.subtext
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                }

                Row {
                    id: themeRow
                    width: parent.width
                    spacing: 6

                    Repeater {
                        model: [
                            { mode: "dark", label: "Dark" },
                            { mode: "light", label: "Light" }
                        ]

                        Rectangle {
                            id: themeBtn
                            required property var modelData
                            readonly property bool selected:
                                root.themeMode === themeBtn.modelData.mode
                            width: (themeRow.width - 6) / 2
                            height: 28
                            radius: 7
                            color: selected ? Theme.blue
                                 : themeBtnArea.containsMouse
                                   ? Theme.surfaceHover : Theme.surface

                            Text {
                                anchors.centerIn: parent
                                text: themeBtn.modelData.label
                                color: themeBtn.selected ? Theme.bg : Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: themeBtn.selected
                                            ? Font.DemiBold : Font.Normal
                            }

                            MouseArea {
                                id: themeBtnArea
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: root.themeModeRequested(
                                    themeBtn.modelData.mode)
                            }
                        }
                    }
                }
            }
        }

        // Quick toggles
        Row {
            visible: root.page === "main"
            width: parent.width
            spacing: 8

            // Wi-Fi toggle
            Rectangle {
                width: (parent.width - 24) / 4
                height: 62
                radius: 10
                color: wifiToggleArea.containsMouse ? Theme.surfaceHover
                     : Networking.wifiEnabled ? Theme.blue : Theme.surface

                Column {
                    anchors.centerIn: parent
                    spacing: 4
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: ""
                        color: Networking.wifiEnabled ? Theme.bg : Theme.subtext
                        font.family: Theme.fontFamily
                        font.pixelSize: 19
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Networking.wifiEnabled ? "Wi-Fi on" : "Wi-Fi off"
                        color: Networking.wifiEnabled ? Theme.bg : Theme.subtext
                        font.family: Theme.fontFamily
                        font.pixelSize: 10
                    }
                }

                MouseArea {
                    id: wifiToggleArea
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: Networking.wifiEnabled = !Networking.wifiEnabled
                }
            }

            // Bluetooth toggle
            Rectangle {
                width: (parent.width - 24) / 4
                height: 62
                radius: 10
                readonly property bool btAvailable: Bluetooth.defaultAdapter !== null
                readonly property bool btEnabled: btAvailable && Bluetooth.defaultAdapter.enabled
                color: btArea.containsMouse ? Theme.surfaceHover
                     : btEnabled ? Theme.blue : Theme.surface
                opacity: btAvailable ? 1 : 0.45

                Column {
                    anchors.centerIn: parent
                    spacing: 4
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: ""
                        color: parent.parent.btEnabled ? Theme.bg : Theme.subtext
                        font.family: Theme.fontFamily
                        font.pixelSize: 17
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: parent.parent.btAvailable ? (parent.parent.btEnabled ? "BT on" : "BT off") : "No BT"
                        color: parent.parent.btEnabled ? Theme.bg : Theme.subtext
                        font.family: Theme.fontFamily
                        font.pixelSize: 10
                    }
                }

                MouseArea {
                    id: btArea
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: parent.btAvailable
                    onClicked: Bluetooth.defaultAdapter.enabled = !Bluetooth.defaultAdapter.enabled
                }
            }

            // Lock
            Rectangle {
                width: (parent.width - 24) / 4
                height: 62
                radius: 10
                color: lockArea.containsMouse ? Theme.surfaceHover : Theme.surface

                Column {
                    anchors.centerIn: parent
                    spacing: 4
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: ""
                        color: Theme.subtext
                        font.family: Theme.fontFamily
                        font.pixelSize: 17
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "Lock"
                        color: Theme.subtext
                        font.family: Theme.fontFamily
                        font.pixelSize: 10
                    }
                }

                MouseArea {
                    id: lockArea
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: {
                        root.closeRequested()
                        root.lockRequested()
                    }
                }
            }

            // Idle inhibitor (Focus / Caffeine)
            Rectangle {
                width: (parent.width - 24) / 4
                height: 62
                radius: 10
                color: focusArea.containsMouse ? Theme.surfaceHover
                     : root.idleInhibited ? Theme.mauve : Theme.surface

                Column {
                    anchors.centerIn: parent
                    spacing: 4
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: ""
                        color: root.idleInhibited ? Theme.bg : Theme.subtext
                        font.family: Theme.fontFamily
                        font.pixelSize: 17
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: root.idleInhibited ? "Focus on" : "Focus"
                        color: root.idleInhibited ? Theme.bg : Theme.subtext
                        font.family: Theme.fontFamily
                        font.pixelSize: 10
                    }
                }

                MouseArea {
                    id: focusArea
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: root.idleInhibitToggled()
                }
            }
        }

        // Media player (MPRIS) compact card
        Rectangle {
            id: mediaCard
            visible: root.page === "main" && root.mprisPlayer !== null
            width: parent.width
            height: 86
            radius: 10
            color: Theme.surface

            MouseArea {
                anchors.fill: parent
                onClicked: root.goPage("media")
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                anchors.topMargin: 10
                anchors.bottomMargin: 16
                spacing: 10

                Rectangle {
                    Layout.alignment: Qt.AlignVCenter
                    width: 48
                    height: 48
                    radius: 8
                    color: Theme.bg
                    clip: true

                    Image {
                        id: mediaArt
                        anchors.fill: parent
                        source: root.mprisPlayer && root.mprisPlayer.trackArtUrl
                                ? root.mprisPlayer.trackArtUrl : ""
                        fillMode: Image.PreserveAspectCrop
                        visible: status === Image.Ready
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: !mediaArt.visible
                        text: ""
                        color: Theme.muted
                        font.family: Theme.fontFamily
                        font.pixelSize: 20
                    }
                }

                Column {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 2

                    RowLayout {
                        width: parent.width
                        spacing: 4

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: root.mprisPlayer
                                  ? (root.mprisPlayer.trackTitle || "Nothing playing") : ""
                            color: Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }

                        Text {
                            text: "›"
                            color: Theme.subtext
                            font.pixelSize: 14
                        }
                    }

                    Text {
                        width: parent.width
                        text: root.mprisArtistAlbum(root.mprisPlayer)
                        color: Theme.subtext
                        font.family: Theme.fontFamily
                        font.pixelSize: 10
                        elide: Text.ElideRight
                        visible: text !== ""
                    }

                    Row {
                        spacing: 10

                        Item {
                            width: 22
                            height: 22
                            Text {
                                anchors.centerIn: parent
                                text: ""
                                color: root.mprisPlayer && root.mprisPlayer.canGoPrevious
                                       ? Theme.text : Theme.muted
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                            }
                            MouseArea {
                                anchors.fill: parent
                                enabled: root.mprisPlayer && root.mprisPlayer.canGoPrevious
                                onClicked: root.mprisPlayer.previous()
                            }
                        }

                        Item {
                            width: 22
                            height: 22
                            Text {
                                anchors.centerIn: parent
                                text: root.mprisPlayer && root.mprisPlayer.isPlaying ? "" : ""
                                color: root.mprisPlayer && root.mprisPlayer.canTogglePlaying
                                       ? Theme.text : Theme.muted
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                            }
                            MouseArea {
                                anchors.fill: parent
                                enabled: root.mprisPlayer && root.mprisPlayer.canTogglePlaying
                                onClicked: root.mprisPlayer.togglePlaying()
                            }
                        }

                        Item {
                            width: 22
                            height: 22
                            Text {
                                anchors.centerIn: parent
                                text: ""
                                color: root.mprisPlayer && root.mprisPlayer.canGoNext
                                       ? Theme.text : Theme.muted
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                            }
                            MouseArea {
                                anchors.fill: parent
                                enabled: root.mprisPlayer && root.mprisPlayer.canGoNext
                                onClicked: root.mprisPlayer.next()
                            }
                        }
                    }
                }
            }

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                anchors.bottomMargin: 5
                height: 3
                radius: 1.5
                color: Theme.surfaceAlt

                Rectangle {
                    width: parent.width * root.mediaSeekFraction
                    height: parent.height
                    radius: 1.5
                    color: Theme.blue
                }
            }
        }

        // Media detail page
        Column {
            visible: root.page === "media"
            width: parent.width
            spacing: 10

            Text {
                visible: root.mprisPlayer === null
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: "No active media player"
                color: Theme.muted
                font.family: Theme.fontFamily
                font.pixelSize: 12
            }

            Column {
                visible: root.mprisPlayers.length > 1
                width: parent.width
                spacing: 4

                Text {
                    text: "Player"
                    color: Theme.subtext
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                }

                Row {
                    id: playerRow
                    width: parent.width
                    spacing: 6

                    Repeater {
                        model: root.mprisPlayers

                        Rectangle {
                            id: playerChip
                            required property var modelData
                            readonly property bool selected: root.mprisPlayer
                                    && root.mediaPlayerKey(root.mprisPlayer)
                                       === root.mediaPlayerKey(playerChip.modelData)
                            width: (playerRow.width - 6 * Math.max(0, root.mprisPlayers.length - 1))
                                   / Math.max(1, root.mprisPlayers.length)
                            height: 28
                            radius: 7
                            color: selected ? Theme.blue
                                 : playerChipArea.containsMouse ? Theme.surfaceHover
                                 : Theme.surface

                            Text {
                                anchors.fill: parent
                                anchors.leftMargin: 4
                                anchors.rightMargin: 4
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: playerChip.modelData.identity || "Player"
                                color: playerChip.selected ? Theme.bg : Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.weight: playerChip.selected ? Font.DemiBold : Font.Normal
                                elide: Text.ElideRight
                            }

                            MouseArea {
                                id: playerChipArea
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: {
                                    root.mediaSeeking = false
                                    root.mediaPlayerId = root.mediaPlayerKey(playerChip.modelData)
                                }
                            }
                        }
                    }
                }
            }

            Text {
                visible: root.mprisPlayers.length <= 1 && root.mprisPlayer !== null
                text: root.mprisPlayer ? (root.mprisPlayer.identity || "Media") : ""
                color: Theme.subtext
                font.family: Theme.fontFamily
                font.pixelSize: 11
            }

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: root.mprisPlayer !== null
                width: 132
                height: 132
                radius: 12
                color: Theme.bg
                clip: true

                Image {
                    id: mediaPageArt
                    anchors.fill: parent
                    source: root.mprisPlayer && root.mprisPlayer.trackArtUrl
                            ? root.mprisPlayer.trackArtUrl : ""
                    fillMode: Image.PreserveAspectCrop
                    visible: status === Image.Ready
                }

                Text {
                    anchors.centerIn: parent
                    visible: !mediaPageArt.visible
                    text: ""
                    color: Theme.muted
                    font.family: Theme.fontFamily
                    font.pixelSize: 40
                }
            }

            Column {
                visible: root.mprisPlayer !== null
                width: parent.width
                spacing: 2

                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: root.mprisPlayer ? (root.mprisPlayer.trackTitle || "Nothing playing") : ""
                    color: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }

                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: root.mprisArtistAlbum(root.mprisPlayer)
                    color: Theme.subtext
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    elide: Text.ElideRight
                    visible: text !== ""
                }
            }

            // Seek bar
            Column {
                visible: root.mprisPlayer !== null
                width: parent.width
                spacing: 3

                Item {
                    id: seekRow
                    width: parent.width
                    height: 18

                    Rectangle {
                        id: seekTrack
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        height: 6
                        radius: 3
                        color: Theme.surface

                        Rectangle {
                            width: parent.width * root.mediaSeekFraction
                            height: parent.height
                            radius: 3
                            color: Theme.blue
                        }
                    }

                    Rectangle {
                        visible: root.mprisPlayer
                                 && (root.mprisPlayer.canSeek || root.mprisPlayer.positionSupported)
                        x: Math.max(0, Math.min(seekRow.width - width,
                                             seekRow.width * root.mediaSeekFraction - width / 2))
                        anchors.verticalCenter: parent.verticalCenter
                        width: 12
                        height: 12
                        radius: 6
                        color: Theme.blue
                    }

                    MouseArea {
                        id: seekArea
                        anchors.fill: parent
                        enabled: root.mprisPlayer && root.mprisPlayer.canSeek
                                 && root.mprisLength > 0
                        onPressed: mouse => {
                            root.mediaSeeking = true
                            root.mediaSeekPreview = root.seekSecondsAt(mouse.x)
                        }
                        onPositionChanged: mouse => {
                            if (root.mediaSeeking)
                                root.mediaSeekPreview = root.seekSecondsAt(mouse.x)
                        }
                        onReleased: mouse => {
                            if (!root.mediaSeeking) return
                            const target = root.seekSecondsAt(mouse.x)
                            root.mediaSeeking = false
                            root.seekMediaTo(target)
                        }
                        onCanceled: root.mediaSeeking = false
                    }
                }

                RowLayout {
                    width: parent.width

                    Text {
                        text: root.formatTime(root.mediaDisplayPosition)
                        color: Theme.subtext
                        font.family: Theme.monoFamily
                        font.pixelSize: 10
                    }

                    Item { Layout.fillWidth: true; height: 1 }

                    Text {
                        text: root.mprisLength > 0
                              ? root.formatTime(root.mprisLength) : "--:--"
                        color: Theme.subtext
                        font.family: Theme.monoFamily
                        font.pixelSize: 10
                    }
                }
            }

            // Playback controls
            Row {
                visible: root.mprisPlayer !== null
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 8

                Item {
                    width: 32
                    height: 32
                    anchors.verticalCenter: parent.verticalCenter
                    Rectangle {
                        anchors.fill: parent
                        radius: 8
                        color: shuffleArea.containsMouse ? Theme.surfaceHover : "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: ""
                            color: !(root.mprisPlayer && root.mprisPlayer.shuffleSupported)
                                   ? Theme.muted
                                   : root.mprisPlayer.shuffle ? Theme.blue : Theme.subtext
                            opacity: root.mprisPlayer && root.mprisPlayer.shuffleSupported ? 1 : 0.4
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                        }
                    }
                    MouseArea {
                        id: shuffleArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: root.mprisPlayer && root.mprisPlayer.shuffleSupported
                        onClicked: root.mprisPlayer.shuffle = !root.mprisPlayer.shuffle
                    }
                }

                Item {
                    width: 36
                    height: 36
                    anchors.verticalCenter: parent.verticalCenter
                    Rectangle {
                        anchors.fill: parent
                        radius: 8
                        color: prevArea.containsMouse ? Theme.surfaceHover : "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: ""
                            color: root.mprisPlayer && root.mprisPlayer.canGoPrevious
                                   ? Theme.text : Theme.muted
                            font.family: Theme.fontFamily
                            font.pixelSize: 15
                        }
                    }
                    MouseArea {
                        id: prevArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: root.mprisPlayer && root.mprisPlayer.canGoPrevious
                        onClicked: root.mprisPlayer.previous()
                    }
                }

                Rectangle {
                    width: 44
                    height: 44
                    anchors.verticalCenter: parent.verticalCenter
                    radius: 22
                    color: root.mprisPlayer && root.mprisPlayer.canTogglePlaying
                           ? (playArea.containsMouse ? Theme.cyan : Theme.blue)
                           : Theme.surfaceAlt
                    opacity: root.mprisPlayer && root.mprisPlayer.canTogglePlaying ? 1 : 0.5

                    Text {
                        anchors.centerIn: parent
                        text: root.mprisPlayer && root.mprisPlayer.isPlaying ? "" : ""
                        color: Theme.bg
                        font.family: Theme.fontFamily
                        font.pixelSize: 16
                    }

                    MouseArea {
                        id: playArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: root.mprisPlayer && root.mprisPlayer.canTogglePlaying
                        onClicked: root.mprisPlayer.togglePlaying()
                    }
                }

                Item {
                    width: 36
                    height: 36
                    anchors.verticalCenter: parent.verticalCenter
                    Rectangle {
                        anchors.fill: parent
                        radius: 8
                        color: nextArea.containsMouse ? Theme.surfaceHover : "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: ""
                            color: root.mprisPlayer && root.mprisPlayer.canGoNext
                                   ? Theme.text : Theme.muted
                            font.family: Theme.fontFamily
                            font.pixelSize: 15
                        }
                    }
                    MouseArea {
                        id: nextArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: root.mprisPlayer && root.mprisPlayer.canGoNext
                        onClicked: root.mprisPlayer.next()
                    }
                }

                Item {
                    width: 32
                    height: 32
                    anchors.verticalCenter: parent.verticalCenter
                    Rectangle {
                        anchors.fill: parent
                        radius: 8
                        color: repeatArea.containsMouse ? Theme.surfaceHover : "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: ""
                            color: !(root.mprisPlayer && root.mprisPlayer.loopSupported)
                                   ? Theme.muted
                                   : root.mprisPlayer.loopState !== 0
                                     ? Theme.blue : Theme.subtext
                            opacity: root.mprisPlayer && root.mprisPlayer.loopSupported ? 1 : 0.4
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                        }
                        Rectangle {
                            visible: root.mprisPlayer && root.mprisPlayer.loopSupported
                                     && root.mprisPlayer.loopState === 1
                            width: 11
                            height: 11
                            radius: 5.5
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.rightMargin: 2
                            anchors.bottomMargin: 2
                            color: Theme.blue
                            Text {
                                anchors.centerIn: parent
                                text: "1"
                                color: Theme.bg
                                font.family: Theme.fontFamily
                                font.pixelSize: 7
                                font.weight: Font.Bold
                            }
                        }
                    }
                    MouseArea {
                        id: repeatArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: root.mprisPlayer && root.mprisPlayer.loopSupported
                        onClicked: root.cycleLoop()
                    }
                }
            }

            // Player volume
            Column {
                visible: root.mprisPlayer !== null && root.mprisPlayer.volumeSupported
                width: parent.width
                spacing: 4

                Item {
                    width: parent.width
                    height: 18

                    Text {
                        anchors.left: parent.left
                        text: "  Player volume"
                        color: Theme.subtext
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                    }

                    Text {
                        anchors.right: parent.right
                        text: root.mprisPlayer
                              ? Math.round((root.mprisPlayer.volume || 0) * 100) + "%" : "--"
                        color: Theme.text
                        font.family: Theme.monoFamily
                        font.pixelSize: 11
                    }
                }

                Rectangle {
                    id: mediaVolTrack
                    width: parent.width
                    height: 8
                    radius: 4
                    color: Theme.surface

                    readonly property real level: root.mprisPlayer
                            ? Math.max(0, Math.min(1, root.mprisPlayer.volume || 0)) : 0

                    Rectangle {
                        width: parent.width * Math.min(1, parent.level)
                        height: parent.height
                        radius: 4
                        color: Theme.blue
                    }

                    MouseArea {
                        id: mediaVolArea
                        anchors.fill: parent
                        onPressed: mouse => root.setMediaVolume(root.mediaVolumeAt(mouse.x))
                        onPositionChanged: mouse => {
                            if (pressed)
                                root.setMediaVolume(root.mediaVolumeAt(mouse.x))
                        }
                    }
                }
            }
        }

        // Volume slider
        Column {
            visible: root.page === "main" || root.page === "audio"
            width: parent.width
            spacing: 4

            Item {
                width: parent.width
                height: 18
                Text {
                    anchors.left: parent.left
                    text: (root.sink && root.sink.audio && root.sink.audio.muted) ? "  Output (muted)" : "  Output"
                    color: Theme.subtext
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                }
                Text {
                    anchors.right: parent.right
                    text: root.sink && root.sink.audio
                          ? Math.round(root.sink.audio.volume * 100) + "%" : "--"
                    color: Theme.text
                    font.family: Theme.monoFamily
                    font.pixelSize: 11
                }
            }

            Rectangle {
                id: volTrack
                width: parent.width
                height: 8
                radius: 4
                color: Theme.surface

                readonly property real level: root.sink && root.sink.audio
                    ? Math.max(0, Math.min(1, root.sink.audio.volume)) : 0

                Rectangle {
                    width: parent.width * volTrack.level
                    height: parent.height
                    radius: 4
                    color: (root.sink && root.sink.audio && root.sink.audio.muted)
                           ? Theme.muted : Theme.blue
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: root.sink && root.sink.audio
                    onPressed: mouse => {
                        root.sink.audio.muted = false
                        root.sink.audio.volume = Math.max(0, Math.min(1, mouse.x / width))
                    }
                    onPositionChanged: mouse => {
                        if (!pressed) return
                        root.sink.audio.muted = false
                        root.sink.audio.volume = Math.max(0, Math.min(1, mouse.x / width))
                    }
                }
            }
        }

        // Main: output device shortcut
        Rectangle {
            visible: root.page === "main"
            width: parent.width
            height: 30
            radius: 7
            color: mainOutArea.containsMouse ? Theme.surfaceHover : Theme.surface

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                spacing: 6

                Text {
                    text: "Output device"
                    color: Theme.subtext
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                }

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: root.deviceLabel(root.selectedSink)
                    color: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignRight
                }

                Text {
                    text: "›"
                    color: Theme.subtext
                    font.pixelSize: 14
                }
            }

            MouseArea {
                id: mainOutArea
                anchors.fill: parent
                hoverEnabled: true
                onClicked: root.goPage("audio")
            }
        }

        // Main: microphone summary
        Rectangle {
            visible: root.page === "main"
            width: parent.width
            height: 30
            radius: 7
            color: mainMicArea.containsMouse ? Theme.surfaceHover : Theme.surface

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                spacing: 6

                Text {
                    text: (root.source && root.source.audio && root.source.audio.muted) ? "" : ""
                    color: (root.source && root.source.audio && root.source.audio.muted)
                           ? Theme.red : Theme.green
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                }

                Text {
                    text: "Microphone"
                    color: Theme.subtext
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                }

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: root.source && root.source.audio
                          ? (root.source.audio.muted
                             ? "Muted"
                             : Math.round(root.source.audio.volume * 100) + "%")
                          : "--"
                    color: root.source && root.source.audio && root.source.audio.muted
                           ? Theme.muted : Theme.text
                    font.family: Theme.monoFamily
                    font.pixelSize: 11
                    horizontalAlignment: Text.AlignRight
                }

                Text {
                    text: "›"
                    color: Theme.subtext
                    font.pixelSize: 14
                }
            }

            MouseArea {
                id: mainMicArea
                anchors.fill: parent
                hoverEnabled: true
                onClicked: root.goPage("audio")
            }
        }

        // ALSA card profiles
        Column {
            visible: root.page === "audio" && root.audioCards.length > 0
            width: parent.width
            spacing: 4

            Repeater {
                model: root.audioCards

                Column {
                    id: cardColumn
                    required property var modelData
                    width: parent.width
                    spacing: 2

                    Rectangle {
                        width: parent.width
                        height: 30
                        radius: 7
                        color: cardProfileHeaderArea.containsMouse
                               ? Theme.surfaceHover : Theme.surface

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 6

                            Text {
                                text: "Card profile"
                                color: Theme.subtext
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: root.profileShortName(cardColumn.modelData.activeProfile)
                                color: Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                elide: Text.ElideRight
                                horizontalAlignment: Text.AlignRight
                            }

                            Text {
                                text: root.showCardProfiles ? "⌄" : "›"
                                color: Theme.subtext
                                font.pixelSize: 14
                            }
                        }

                        MouseArea {
                            id: cardProfileHeaderArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: root.showCardProfiles = !root.showCardProfiles
                        }
                    }

                    Column {
                        visible: root.showCardProfiles
                        width: parent.width
                        spacing: 2

                        Repeater {
                            model: cardColumn.modelData.profiles

                            Rectangle {
                                id: cardProfileRow
                                required property var modelData
                                readonly property bool selected: cardProfileRow.modelData.active
                                width: parent.width
                                height: 28
                                radius: 6
                                opacity: cardProfileRow.modelData.available
                                         || cardProfileRow.selected ? 1 : 0.45
                                color: cardProfileRow.selected ? Theme.surfaceAlt
                                     : cardProfileRowArea.containsMouse
                                       && (cardProfileRow.modelData.available
                                           || cardProfileRow.selected)
                                       ? Theme.surface : "transparent"

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 6

                                    Text {
                                        text: cardProfileRow.selected ? "●" : "○"
                                        color: cardProfileRow.selected
                                               ? Theme.blue : Theme.muted
                                        font.pixelSize: 10
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: cardProfileRow.modelData.id
                                        color: Theme.text
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        visible: !cardProfileRow.modelData.available
                                                 && !cardProfileRow.selected
                                        text: "unavailable"
                                        color: Theme.muted
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 9
                                    }
                                }

                                MouseArea {
                                    id: cardProfileRowArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    enabled: cardProfileRow.modelData.available
                                             || cardProfileRow.selected
                                    onClicked: root.setCardProfile(
                                        cardColumn.modelData.name,
                                        cardProfileRow.modelData.id)
                                }
                            }
                        }
                    }

                    Text {
                        visible: root.showCardProfiles
                                 && cardColumn.modelData.description !== ""
                        width: parent.width
                        text: cardColumn.modelData.description
                        color: Theme.muted
                        font.family: Theme.fontFamily
                        font.pixelSize: 9
                        elide: Text.ElideRight
                    }
                }
            }
        }

        // Output device picker
        Column {
            visible: root.page === "audio"
            width: parent.width
            spacing: 4

            Rectangle {
                width: parent.width
                height: 30
                radius: 7
                color: outDevArea.containsMouse ? Theme.surfaceHover : Theme.surface

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 6

                    Text {
                        text: "Output device"
                        color: Theme.subtext
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: root.deviceLabel(root.selectedSink)
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        elide: Text.ElideRight
                        horizontalAlignment: Text.AlignRight
                    }

                    Text {
                        text: root.showOutputDevices ? "⌄" : "›"
                        color: Theme.subtext
                        font.pixelSize: 14
                    }
                }

                MouseArea {
                    id: outDevArea
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: root.showOutputDevices = !root.showOutputDevices
                }
            }

            Column {
                visible: root.showOutputDevices
                width: parent.width
                spacing: 2

                Repeater {
                    model: root.outputDevices

                    Rectangle {
                        id: outRow
                        required property var modelData
                        width: parent.width
                        height: 28
                        radius: 6
                        color: root.selectedSink && root.selectedSink.id === outRow.modelData.id
                               ? Theme.surfaceAlt
                               : outRowArea.containsMouse ? Theme.surface : "transparent"

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 6

                            Text {
                                text: root.selectedSink && root.selectedSink.id === outRow.modelData.id ? "●" : "○"
                                color: root.selectedSink && root.selectedSink.id === outRow.modelData.id
                                       ? Theme.blue : Theme.muted
                                font.pixelSize: 10
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: root.deviceLabel(outRow.modelData)
                                color: Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                elide: Text.ElideRight
                            }
                        }

                        MouseArea {
                            id: outRowArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: {
                                Pipewire.preferredDefaultAudioSink = outRow.modelData
                            }
                        }
                    }
                }
            }
        }

        // Microphone slider
        Column {
            visible: root.page === "audio"
            width: parent.width
            spacing: 4

            Item {
                width: parent.width
                height: 18
                Text {
                    anchors.left: parent.left
                    text: (root.source && root.source.audio && root.source.audio.muted) ? "  Microphone (muted)" : "  Microphone"
                    color: Theme.subtext
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                }
                Text {
                    anchors.right: parent.right
                    text: root.source && root.source.audio
                          ? Math.round(root.source.audio.volume * 100) + "%" : "--"
                    color: Theme.text
                    font.family: Theme.monoFamily
                    font.pixelSize: 11
                }
            }

            Rectangle {
                id: micTrack
                width: parent.width
                height: 8
                radius: 4
                color: Theme.surface

                readonly property real level: root.source && root.source.audio
                    ? Math.max(0, Math.min(1, root.source.audio.volume)) : 0

                Rectangle {
                    width: parent.width * micTrack.level
                    height: parent.height
                    radius: 4
                    color: (root.source && root.source.audio && root.source.audio.muted)
                           ? Theme.muted : Theme.green
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: root.source && root.source.audio
                    onPressed: mouse => {
                        root.source.audio.muted = false
                        root.source.audio.volume = Math.max(0, Math.min(1, mouse.x / width))
                    }
                    onPositionChanged: mouse => {
                        if (!pressed) return
                        root.source.audio.muted = false
                        root.source.audio.volume = Math.max(0, Math.min(1, mouse.x / width))
                    }
                }
            }
        }

        // Input device picker
        Column {
            visible: root.page === "audio"
            width: parent.width
            spacing: 4

            Rectangle {
                width: parent.width
                height: 30
                radius: 7
                color: inDevArea.containsMouse ? Theme.surfaceHover : Theme.surface

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 6

                    Text {
                        text: "Input device"
                        color: Theme.subtext
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: root.deviceLabel(root.selectedSource)
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        elide: Text.ElideRight
                        horizontalAlignment: Text.AlignRight
                    }

                    Text {
                        text: root.showInputDevices ? "⌄" : "›"
                        color: Theme.subtext
                        font.pixelSize: 14
                    }
                }

                MouseArea {
                    id: inDevArea
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: root.showInputDevices = !root.showInputDevices
                }
            }

            Column {
                visible: root.showInputDevices
                width: parent.width
                spacing: 2

                Repeater {
                    model: root.inputDevices

                    Rectangle {
                        id: inRow
                        required property var modelData
                        width: parent.width
                        height: 28
                        radius: 6
                        color: root.selectedSource && root.selectedSource.id === inRow.modelData.id
                               ? Theme.surfaceAlt
                               : inRowArea.containsMouse ? Theme.surface : "transparent"

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 6

                            Text {
                                text: root.selectedSource && root.selectedSource.id === inRow.modelData.id ? "●" : "○"
                                color: root.selectedSource && root.selectedSource.id === inRow.modelData.id
                                       ? Theme.blue : Theme.muted
                                font.pixelSize: 10
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: root.deviceLabel(inRow.modelData)
                                color: Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                elide: Text.ElideRight
                            }
                        }

                        MouseArea {
                            id: inRowArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: {
                                Pipewire.preferredDefaultAudioSource = inRow.modelData
                            }
                        }
                    }
                }
            }
        }

        // Microphone processing
        Column {
            visible: root.page === "audio"
            width: parent.width
            spacing: 4

            Text {
                text: "Microphone processing"
                color: Theme.subtext
                font.family: Theme.fontFamily
                font.pixelSize: 11
            }

            Rectangle {
                width: parent.width
                height: 40
                radius: 7
                color: echoCancelArea.containsMouse ? Theme.surfaceHover : Theme.surface

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 8

                    Text {
                        text: ""
                        color: root.echoCancelLoaded ? Theme.blue : Theme.subtext
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                    }

                    Column {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 0

                        Text {
                            width: parent.width
                            text: "Echo cancellation"
                            color: Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }

                        Text {
                            width: parent.width
                            text: root.echoCancelLoaded
                                  ? "Active on default microphone"
                                  : "Off"
                            color: root.echoCancelLoaded ? Theme.blue : Theme.muted
                            font.family: Theme.fontFamily
                            font.pixelSize: 9
                            elide: Text.ElideRight
                        }
                    }

                    Rectangle {
                        width: 38
                        height: 22
                        radius: 5
                        color: root.echoCancelLoaded ? Theme.blue : Theme.surfaceAlt

                        Text {
                            anchors.centerIn: parent
                            text: root.echoCancelLoaded ? "On" : "Off"
                            color: root.echoCancelLoaded ? Theme.bg : Theme.subtext
                            font.family: Theme.fontFamily
                            font.pixelSize: 9
                            font.weight: Font.DemiBold
                        }
                    }
                }

                MouseArea {
                    id: echoCancelArea
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: root.toggleEchoCancel()
                }
            }
        }

        // Per-application mixer
        Column {
            width: parent.width
            spacing: 6
            visible: root.page === "audio" && root.appStreams.length > 0

            Text {
                text: "Applications"
                color: Theme.subtext
                font.family: Theme.fontFamily
                font.pixelSize: 11
            }

            Repeater {
                model: root.appStreams

                Rectangle {
                    id: appRow
                    required property var modelData
                    width: parent.width
                    height: 52
                    radius: 8
                    color: Theme.surface

                    Column {
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 4

                        RowLayout {
                            width: parent.width
                            spacing: 6

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: root.streamLabel(appRow.modelData)
                                      + (root.streamIsInput(appRow.modelData) ? " (mic)" : "")
                                color: Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                elide: Text.ElideRight
                            }

                            Text {
                                text: Math.round((appRow.modelData.audio
                                                  ? appRow.modelData.audio.volume : 0) * 100) + "%"
                                color: Theme.text
                                font.family: Theme.monoFamily
                                font.pixelSize: 10
                            }

                            Item {
                                width: 18
                                height: 18

                                Text {
                                    anchors.centerIn: parent
                                    text: root.streamIsInput(appRow.modelData)
                                          ? ((appRow.modelData.audio && appRow.modelData.audio.muted) ? "" : "")
                                          : ((appRow.modelData.audio && appRow.modelData.audio.muted) ? "" : "")
                                    color: appRow.modelData.audio && appRow.modelData.audio.muted
                                           ? Theme.muted : Theme.blue
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: {
                                        if (appRow.modelData.audio)
                                            appRow.modelData.audio.muted = !appRow.modelData.audio.muted
                                    }
                                }
                            }
                        }

                        Rectangle {
                            id: appTrack
                            width: parent.width
                            height: 6
                            radius: 3
                            color: Theme.bg

                            readonly property real level: appRow.modelData.audio
                                ? Math.max(0, Math.min(1, appRow.modelData.audio.volume)) : 0

                            Rectangle {
                                width: parent.width * appTrack.level
                                height: parent.height
                                radius: 3
                                color: appRow.modelData.audio && appRow.modelData.audio.muted
                                       ? Theme.muted : Theme.blue
                            }

                            MouseArea {
                                anchors.fill: parent
                                enabled: appRow.modelData.audio !== null
                                onPressed: mouse => {
                                    appRow.modelData.audio.muted = false
                                    appRow.modelData.audio.volume = Math.max(0, Math.min(1, mouse.x / width))
                                }
                                onPositionChanged: mouse => {
                                    if (!pressed) return
                                    appRow.modelData.audio.muted = false
                                    appRow.modelData.audio.volume = Math.max(0, Math.min(1, mouse.x / width))
                                }
                            }
                        }
                    }
                }
            }
        }

        // Brightness slider
        Column {
            visible: root.page === "main"
            width: parent.width
            spacing: 4

            Item {
                width: parent.width
                height: 18
                Text {
                    anchors.left: parent.left
                    text: "󰃠  Brightness"
                    color: Theme.subtext
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                }
                Text {
                    anchors.right: parent.right
                    text: root.brightness + "%"
                    color: Theme.text
                    font.family: Theme.monoFamily
                    font.pixelSize: 11
                }
            }

            Rectangle {
                id: brightTrack
                width: parent.width
                height: 8
                radius: 4
                color: Theme.surface

                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, root.brightness / 100))
                    height: parent.height
                    radius: 4
                    color: Theme.yellow
                }

                MouseArea {
                    anchors.fill: parent
                    onPressed: mouse => root.setBrightness(mouse.x / width * 100)
                    onPositionChanged: mouse => {
                        if (pressed) root.setBrightness(mouse.x / width * 100)
                    }
                }
            }
        }

        // Battery + power mode
        Rectangle {
            visible: root.page === "main" && UPower.displayDevice
                     && UPower.displayDevice.ready && UPower.displayDevice.isLaptopBattery
            width: parent.width
            height: powerCardColumn.implicitHeight + 24
            radius: 9
            color: Theme.surface

            Column {
                id: powerCardColumn
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 12
                spacing: 8

                RowLayout {
                    width: parent.width
                    spacing: 10

                    Text {
                        text: ""
                        color: Theme.green
                        font.family: Theme.fontFamily
                        font.pixelSize: 16
                        Layout.alignment: Qt.AlignVCenter
                    }

                    Column {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 1

                        Text {
                            text: Math.round((UPower.displayDevice ? UPower.displayDevice.percentage : 0) * 100) + "%"
                            color: Theme.text
                            font.family: Theme.monoFamily
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }

                        Text {
                            width: parent.width
                            text: root.batterySummary()
                            color: Theme.subtext
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            elide: Text.ElideRight
                        }
                    }
                }

                Row {
                    id: powerModeRow
                    width: parent.width
                    spacing: 6

                    Repeater {
                        model: [
                            { profile: PowerProfile.PowerSaver, label: "Saver" },
                            { profile: PowerProfile.Balanced, label: "Balanced" },
                            { profile: PowerProfile.Performance, label: "Performance" }
                        ]

                        Rectangle {
                            id: profileBtn
                            required property var modelData
                            width: (powerModeRow.width - 12) / 3
                            height: 28
                            radius: 7
                            readonly property bool selected: PowerProfiles.profile === profileBtn.modelData.profile
                            readonly property bool unavailable: profileBtn.modelData.profile === PowerProfile.Performance
                                                               && !PowerProfiles.hasPerformanceProfile
                            color: selected ? Theme.blue
                                 : profileArea.containsMouse ? Theme.surfaceHover
                                 : Theme.bg
                            opacity: unavailable ? 0.4 : 1

                            Text {
                                anchors.centerIn: parent
                                text: profileBtn.modelData.label
                                color: profileBtn.selected ? Theme.bg : Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: profileBtn.selected ? Font.DemiBold : Font.Normal
                            }

                            MouseArea {
                                id: profileArea
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: !profileBtn.unavailable
                                onClicked: PowerProfiles.profile = profileBtn.modelData.profile
                            }
                        }
                    }
                }
            }
        }

        // Main: Bluetooth shortcut
        Rectangle {
            visible: root.page === "main" && root.btAdapter !== null
            width: parent.width
            height: 30
            radius: 7
            color: mainBtArea.containsMouse ? Theme.surfaceHover : Theme.surface

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                spacing: 6

                Text {
                    text: "Bluetooth"
                    color: Theme.subtext
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                }

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: root.btAdapterLabel
                    color: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignRight
                }

                Text {
                    text: "›"
                    color: Theme.subtext
                    font.pixelSize: 14
                }
            }

            MouseArea {
                id: mainBtArea
                anchors.fill: parent
                hoverEnabled: true
                onClicked: root.goPage("bluetooth")
            }
        }

        // Main: Wi-Fi shortcut
        Rectangle {
            visible: root.page === "main" && Networking.wifiEnabled
            width: parent.width
            height: 30
            radius: 7
            color: mainWifiArea.containsMouse ? Theme.surfaceHover : Theme.surface

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                spacing: 6

                Text {
                    text: "Wi-Fi"
                    color: Theme.subtext
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                }

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: root.connectedWifiLabel
                    color: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignRight
                }

                Text {
                    text: "›"
                    color: Theme.subtext
                    font.pixelSize: 14
                }
            }

            MouseArea {
                id: mainWifiArea
                anchors.fill: parent
                hoverEnabled: true
                onClicked: root.goPage("network")
            }
        }

        // Main: Wallpaper shortcut
        Rectangle {
            visible: root.page === "main"
            width: parent.width
            height: 30
            radius: 7
            color: mainWpArea.containsMouse ? Theme.surfaceHover : Theme.surface

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                spacing: 6

                Text {
                    text: "Wallpaper"
                    color: Theme.subtext
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                }

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: (root.baseName(root.currentWallpaperPath) || "--")
                          + (root.wallpaperSlideshow ? " · Slideshow" : "")
                    color: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignRight
                }

                Text {
                    text: "›"
                    color: Theme.subtext
                    font.pixelSize: 14
                }
            }

            MouseArea {
                id: mainWpArea
                anchors.fill: parent
                hoverEnabled: true
                onClicked: root.goPage("wallpaper")
            }
        }

        // Wallpaper page
        Column {
            visible: root.page === "wallpaper"
            width: parent.width
            spacing: 10

            Rectangle {
                width: parent.width
                height: 150
                radius: 9
                color: Theme.bg
                clip: true

                Image {
                    anchors.fill: parent
                    source: root.currentWallpaperPath ? "file://" + root.currentWallpaperPath : ""
                    fillMode: root.wallpaperPreviewFillMode
                    asynchronous: true
                    visible: root.currentWallpaperPath !== ""
                }

                Text {
                    anchors.centerIn: parent
                    visible: root.currentWallpaperPath === ""
                    text: "No wallpapers found"
                    color: Theme.muted
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                }
            }

            RowLayout {
                width: parent.width
                spacing: 8

                Column {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 1

                    Text {
                        width: parent.width
                        text: root.baseName(root.currentWallpaperPath) || "No wallpaper"
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }

                    Text {
                        text: root.wallpaperList.length > 0
                              ? (root.wallpaperIndex + 1) + " / " + root.wallpaperList.length
                              : "0 / 0"
                        color: Theme.subtext
                        font.family: Theme.monoFamily
                        font.pixelSize: 10
                    }
                }
            }

            RowLayout {
                width: parent.width
                spacing: 6

                Rectangle {
                    Layout.fillWidth: true
                    height: 30
                    radius: 7
                    color: wpPrevArea.containsMouse ? Theme.surfaceHover : Theme.surface

                    Text {
                        anchors.centerIn: parent
                        text: "‹ Previous"
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                    }

                    MouseArea {
                        id: wpPrevArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: root.wallpaperPrevRequested()
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 30
                    radius: 7
                    color: wpNextArea.containsMouse ? Theme.surfaceHover : Theme.surface

                    Text {
                        anchors.centerIn: parent
                        text: "Next ›"
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                    }

                    MouseArea {
                        id: wpNextArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: root.wallpaperNextRequested()
                    }
                }
            }

            Rectangle {
                width: parent.width
                height: 30
                radius: 7
                color: slideToggleArea.containsMouse ? Theme.surfaceHover : Theme.surface

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 6

                    Text {
                        text: "Slideshow"
                        color: Theme.subtext
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                    }

                    Text {
                        Layout.fillWidth: true
                        text: root.wallpaperSlideshow ? "On" : "Off"
                        color: root.wallpaperSlideshow ? Theme.green : Theme.muted
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        horizontalAlignment: Text.AlignRight
                    }
                }

                MouseArea {
                    id: slideToggleArea
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: root.wallpaperSlideshowToggled()
                }
            }

            Column {
                width: parent.width
                spacing: 4

                Text {
                    text: "Slideshow interval"
                    color: Theme.subtext
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                }

                Row {
                    id: intervalRow
                    width: parent.width
                    spacing: 6

                    Repeater {
                        model: [
                            { seconds: 300, label: "5m" },
                            { seconds: 900, label: "15m" },
                            { seconds: 1800, label: "30m" },
                            { seconds: 3600, label: "1h" }
                        ]

                        Rectangle {
                            id: intervalBtn
                            required property var modelData
                            readonly property bool selected: root.wallpaperInterval === intervalBtn.modelData.seconds
                            width: (intervalRow.width - 18) / 4
                            height: 28
                            radius: 7
                            color: selected ? Theme.blue
                                 : intervalArea.containsMouse ? Theme.surfaceHover
                                 : Theme.surface

                            Text {
                                anchors.centerIn: parent
                                text: intervalBtn.modelData.label
                                color: intervalBtn.selected ? Theme.bg : Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: intervalBtn.selected ? Font.DemiBold : Font.Normal
                            }

                            MouseArea {
                                id: intervalArea
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: root.wallpaperIntervalRequested(intervalBtn.modelData.seconds)
                            }
                        }
                    }
                }
            }

            Column {
                width: parent.width
                spacing: 4

                Text {
                    text: "Fit mode"
                    color: Theme.subtext
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                }

                Row {
                    id: fitRow
                    width: parent.width
                    spacing: 6

                    Repeater {
                        model: [
                            { mode: "crop", label: "Crop" },
                            { mode: "fit", label: "Fit" },
                            { mode: "stretch", label: "Stretch" },
                            { mode: "tile", label: "Tile" }
                        ]

                        Rectangle {
                            id: fitBtn
                            required property var modelData
                            readonly property bool selected:
                                root.wallpaperFitMode === fitBtn.modelData.mode
                            width: (fitRow.width - 18) / 4
                            height: 28
                            radius: 7
                            color: selected ? Theme.blue
                                 : fitModeArea.containsMouse ? Theme.surfaceHover
                                 : Theme.surface

                            Text {
                                anchors.centerIn: parent
                                text: fitBtn.modelData.label
                                color: fitBtn.selected ? Theme.bg : Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: fitBtn.selected ? Font.DemiBold : Font.Normal
                            }

                            MouseArea {
                                id: fitModeArea
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: root.wallpaperFitModeRequested(
                                    fitBtn.modelData.mode)
                            }
                        }
                    }
                }
            }

            Column {
                width: parent.width
                spacing: 4

                Text {
                    text: "Monitors"
                    color: Theme.subtext
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                }

                Repeater {
                    model: Quickshell.screens

                    Rectangle {
                        id: monitorRow
                        required property var modelData
                        readonly property string screenName:
                            modelData && modelData.name ? modelData.name : "Screen"
                        readonly property string assignedPath:
                            root.monitorWallpapers && root.monitorWallpapers[screenName]
                            ? root.monitorWallpapers[screenName] : ""
                        width: parent.width
                        height: 44
                        radius: 7
                        color: Theme.surface

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 8

                            Column {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 0

                                Text {
                                    width: parent.width
                                    text: monitorRow.screenName
                                    color: Theme.text
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                }

                                Text {
                                    width: parent.width
                                    text: monitorRow.assignedPath !== ""
                                          ? root.baseName(monitorRow.assignedPath)
                                          : "Follows global wallpaper"
                                    color: monitorRow.assignedPath !== ""
                                           ? Theme.blue : Theme.muted
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 9
                                    elide: Text.ElideRight
                                }
                            }

                            Rectangle {
                                width: 78
                                height: 24
                                radius: 5
                                enabled: monitorRow.assignedPath !== ""
                                         || root.currentWallpaperPath !== ""
                                opacity: enabled ? 1 : 0.45
                                color: monitorRow.assignedPath !== ""
                                       ? (monitorClearArea.containsMouse
                                          ? Theme.surfaceHover : Theme.surfaceAlt)
                                       : (monitorAssignArea.containsMouse
                                          ? Theme.blue : Theme.surfaceAlt)

                                Text {
                                    anchors.centerIn: parent
                                    text: monitorRow.assignedPath !== ""
                                          ? "Use global" : "Assign current"
                                    color: monitorRow.assignedPath !== ""
                                           ? Theme.text : Theme.blue
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 9
                                }

                                MouseArea {
                                    id: monitorAssignArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    enabled: monitorRow.assignedPath !== ""
                                             || root.currentWallpaperPath !== ""
                                    onClicked: {
                                        if (monitorRow.assignedPath !== "")
                                            root.monitorWallpaperClearRequested(
                                                monitorRow.screenName)
                                        else
                                            root.monitorWallpaperAssignRequested(
                                                monitorRow.screenName,
                                                root.currentWallpaperPath)
                                    }
                                }

                                MouseArea {
                                    id: monitorClearArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    visible: monitorRow.assignedPath !== ""
                                    onClicked: root.monitorWallpaperClearRequested(
                                        monitorRow.screenName)
                                }
                            }
                        }
                    }
                }
            }

            Text {
                width: parent.width
                text: "Add images to ~/.config/btw/wallpapers for a slideshow."
                color: Theme.muted
                font.family: Theme.fontFamily
                font.pixelSize: 10
                wrapMode: Text.Wrap
                visible: root.wallpaperList.length <= 1
            }
        }

        // Bluetooth section
        Column {
            width: parent.width
            spacing: 6
            visible: root.page === "bluetooth" && root.btAdapter !== null

            Rectangle {
                width: parent.width
                height: 30
                radius: 7
                color: btHeaderArea.containsMouse ? Theme.surfaceHover : Theme.surface

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 6

                    Text {
                        text: "Bluetooth"
                        color: Theme.subtext
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: root.btAdapterLabel
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        elide: Text.ElideRight
                        horizontalAlignment: Text.AlignRight
                    }

                    Text {
                        text: root.showBluetoothDevices ? "⌄" : "›"
                        color: Theme.subtext
                        font.pixelSize: 14
                    }
                }

                MouseArea {
                    id: btHeaderArea
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: {
                        root.showBluetoothDevices = !root.showBluetoothDevices
                        if (!root.showBluetoothDevices && root.btAdapter)
                            root.btAdapter.discovering = false
                    }
                }
            }

            Column {
                visible: root.showBluetoothDevices
                width: parent.width
                spacing: 4

                Text {
                    visible: !root.btAdapter || !root.btAdapter.enabled
                    text: "Bluetooth is off"
                    color: Theme.muted
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                }

                Column {
                    visible: root.btAdapter && root.btAdapter.enabled
                    width: parent.width
                    spacing: 4

                    Rectangle {
                        width: parent.width
                        height: 30
                        radius: 7
                        color: scanArea.containsMouse ? Theme.surfaceHover : Theme.surface

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 6

                            Text {
                                text: ""
                                color: root.btAdapter && root.btAdapter.discovering
                                       ? Theme.blue : Theme.subtext
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                            }

                            Text {
                                Layout.fillWidth: true
                                text: root.btAdapter && root.btAdapter.discovering
                                      ? "Scanning…" : "Scan for devices"
                                color: Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                            }

                            Text {
                                text: root.btAdapter && root.btAdapter.discovering ? "Stop" : "Scan"
                                color: Theme.cyan
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                            }
                        }

                        MouseArea {
                            id: scanArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: {
                                if (root.btAdapter)
                                    root.btAdapter.discovering = !root.btAdapter.discovering
                            }
                        }
                    }

                    Text {
                        visible: root.btDevices.length === 0
                        text: "No devices found"
                        color: Theme.muted
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                    }

                    Repeater {
                        model: root.btDevices

                        Rectangle {
                            id: btRow
                            required property var modelData
                            width: parent.width
                            height: 38
                            radius: 7
                            color: modelData.connected ? Theme.surfaceAlt : "transparent"

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                spacing: 6

                                Text {
                                    text: ""
                                    color: btRow.modelData.connected ? Theme.blue : Theme.subtext
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    Layout.alignment: Qt.AlignVCenter
                                }

                                Column {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 0

                                    Text {
                                        width: parent.width
                                        text: root.btDeviceName(btRow.modelData)
                                        color: Theme.text
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        width: parent.width
                                        text: root.btDeviceStatus(btRow.modelData)
                                        color: btRow.modelData.connected ? Theme.blue : Theme.muted
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 9
                                        elide: Text.ElideRight
                                    }
                                }

                                Row {
                                    spacing: 4
                                    Layout.alignment: Qt.AlignVCenter

                                    Rectangle {
                                        visible: btRow.modelData.pairing
                                        width: 48
                                        height: 22
                                        radius: 5
                                        color: cancelPairArea.containsMouse ? Theme.surfaceHover : Theme.surfaceAlt
                                        Text {
                                            anchors.centerIn: parent
                                            text: "Cancel"
                                            color: Theme.text
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 9
                                        }
                                        MouseArea {
                                            id: cancelPairArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            onClicked: btRow.modelData.cancelPair()
                                        }
                                    }

                                    Rectangle {
                                        visible: !btRow.modelData.pairing && btRow.modelData.connected
                                        width: 66
                                        height: 22
                                        radius: 5
                                        color: discArea.containsMouse ? Theme.surfaceHover : Theme.surfaceAlt
                                        Text {
                                            anchors.centerIn: parent
                                            text: "Disconnect"
                                            color: Theme.text
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 9
                                        }
                                        MouseArea {
                                            id: discArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            onClicked: btRow.modelData.disconnect()
                                        }
                                    }

                                    Rectangle {
                                        visible: !btRow.modelData.pairing && !btRow.modelData.connected
                                                 && btRow.modelData.paired
                                        width: 54
                                        height: 22
                                        radius: 5
                                        color: connArea.containsMouse ? Theme.blue : Theme.surfaceAlt
                                        Text {
                                            anchors.centerIn: parent
                                            text: "Connect"
                                            color: connArea.containsMouse ? Theme.bg : Theme.text
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 9
                                        }
                                        MouseArea {
                                            id: connArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            onClicked: btRow.modelData.connect()
                                        }
                                    }

                                    Rectangle {
                                        visible: !btRow.modelData.pairing && !btRow.modelData.connected
                                                 && !btRow.modelData.paired
                                        width: 38
                                        height: 22
                                        radius: 5
                                        color: pairArea.containsMouse ? Theme.blue : Theme.surfaceAlt
                                        Text {
                                            anchors.centerIn: parent
                                            text: "Pair"
                                            color: pairArea.containsMouse ? Theme.bg : Theme.text
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 9
                                        }
                                        MouseArea {
                                            id: pairArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            onClicked: btRow.modelData.pair()
                                        }
                                    }

                                    Rectangle {
                                        visible: btRow.modelData.paired && !btRow.modelData.pairing
                                        width: 46
                                        height: 22
                                        radius: 5
                                        color: forgetArea.containsMouse ? Theme.surfaceHover : "transparent"
                                        Text {
                                            anchors.centerIn: parent
                                            text: "Forget"
                                            color: Theme.muted
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 9
                                        }
                                        MouseArea {
                                            id: forgetArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            onClicked: btRow.modelData.forget()
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // VPN section
        Rectangle {
            visible: root.page === "network"
                     && (root.protonVpnAvailable || root.customVpnConnections.length > 0)
            width: parent.width
            height: vpnContent.implicitHeight + 20
            radius: 9
            color: Theme.surface

            Column {
                id: vpnContent
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 10
                spacing: 6

                RowLayout {
                    width: parent.width
                    spacing: 6

                    Text {
                        text: "VPN"
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                    }

                    Item { Layout.fillWidth: true; height: 1 }

                    Text {
                        text: root.vpnBusy || root.vpnConnecting
                              ? "Working…"
                              : (root.vpnActive ? "Connected" : "Disconnected")
                        color: root.vpnBusy || root.vpnConnecting
                               ? Theme.yellow
                               : (root.vpnActive ? Theme.green : Theme.muted)
                        font.family: Theme.fontFamily
                        font.pixelSize: 10
                    }
                }

                Text {
                    visible: root.vpnError !== ""
                    width: parent.width
                    text: root.vpnError
                    color: Theme.red
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    wrapMode: Text.Wrap
                }

                Rectangle {
                    visible: root.protonVpnAvailable
                    width: parent.width
                    height: 36
                    radius: 6
                    color: Theme.surfaceAlt

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: 6

                        Text {
                            text: ""
                            color: root.protonVpnStatus === "connected"
                                   ? Theme.green : Theme.subtext
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                        }

                        Column {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 0

                            Text {
                                width: parent.width
                                text: "Proton VPN"
                                color: Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                elide: Text.ElideRight
                            }

                            Text {
                                width: parent.width
                                text: root.protonVpnStatus === "connected"
                                      ? "Connected"
                                      : root.protonVpnStatus === "connecting"
                                        ? "Connecting…" : "Disconnected"
                                color: root.protonVpnStatus === "connected"
                                       ? Theme.green
                                       : root.protonVpnStatus === "connecting"
                                         ? Theme.yellow : Theme.muted
                                font.family: Theme.fontFamily
                                font.pixelSize: 9
                                elide: Text.ElideRight
                            }
                        }

                        Rectangle {
                            width: 74
                            height: 24
                            radius: 5
                            opacity: root.vpnBusy ? 0.5 : 1
                            color: root.protonVpnStatus === "connected"
                                   ? (protonVpnButton.containsMouse
                                      ? Theme.surfaceHover : Theme.surface)
                                   : (protonVpnButton.containsMouse
                                      ? Theme.cyan : Theme.blue)

                            Text {
                                anchors.centerIn: parent
                                text: root.protonVpnStatus === "connecting"
                                      ? "Cancel"
                                      : (root.protonVpnStatus === "connected"
                                         ? "Disconnect" : "Connect")
                                color: root.protonVpnStatus === "connected"
                                       ? Theme.text : Theme.bg
                                font.family: Theme.fontFamily
                                font.pixelSize: 9
                                font.weight: Font.DemiBold
                            }

                            MouseArea {
                                id: protonVpnButton
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: !root.vpnBusy
                                onClicked: root.toggleProtonVpn()
                            }
                        }
                    }
                }

                Repeater {
                    model: root.customVpnConnections

                    Rectangle {
                        id: vpnRow
                        required property var modelData
                        width: parent.width
                        height: 36
                        radius: 6
                        color: Theme.surfaceAlt

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            spacing: 6

                            Text {
                                text: ""
                                color: vpnRow.modelData.active
                                       ? Theme.green : Theme.subtext
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                            }

                            Column {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 0

                                Text {
                                    width: parent.width
                                    text: vpnRow.modelData.name
                                    color: Theme.text
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                }

                                Text {
                                    width: parent.width
                                    text: vpnRow.modelData.active
                                          ? "Connected" : "Disconnected"
                                    color: vpnRow.modelData.active
                                           ? Theme.green : Theme.muted
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 9
                                    elide: Text.ElideRight
                                }
                            }

                            Rectangle {
                                width: 74
                                height: 24
                                radius: 5
                                opacity: root.vpnBusy ? 0.5 : 1
                                color: vpnRow.modelData.active
                                       ? (vpnRowButton.containsMouse
                                          ? Theme.surfaceHover : Theme.surface)
                                       : (vpnRowButton.containsMouse
                                          ? Theme.cyan : Theme.blue)

                                Text {
                                    anchors.centerIn: parent
                                    text: vpnRow.modelData.active
                                          ? "Disconnect" : "Connect"
                                    color: vpnRow.modelData.active
                                           ? Theme.text : Theme.bg
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 9
                                    font.weight: Font.DemiBold
                                }

                                MouseArea {
                                    id: vpnRowButton
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    enabled: !root.vpnBusy
                                    onClicked: root.toggleVpn(vpnRow.modelData)
                                }
                            }
                        }
                    }
                }
            }
        }

        // Wired network section
        Rectangle {
            visible: root.page === "network" && root.wiredDevice !== null
            width: parent.width
            height: wiredContent.implicitHeight + 20
            radius: 9
            color: Theme.surface

            Column {
                id: wiredContent
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 10
                spacing: 6

                RowLayout {
                    width: parent.width
                    spacing: 6

                    Text {
                        text: "Ethernet"
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                    }

                    Item { Layout.fillWidth: true; height: 1 }

                    Text {
                        text: root.wiredDevice && root.wiredDevice.connected
                              ? "Connected" : "Disconnected"
                        color: root.wiredDevice && root.wiredDevice.connected
                               ? Theme.green : Theme.muted
                        font.family: Theme.fontFamily
                        font.pixelSize: 10
                    }
                }

                Text {
                    visible: root.wiredDevice && !root.wiredDevice.hasLink
                    width: parent.width
                    text: "No cable connected"
                    color: Theme.muted
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                }

                Column {
                    visible: root.wiredDevice && root.wiredDevice.hasLink
                    width: parent.width
                    spacing: 4

                    RowLayout {
                        width: parent.width
                        spacing: 6

                        Text {
                            text: "Interface"
                            color: Theme.subtext
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                        }

                        Item { Layout.fillWidth: true; height: 1 }

                        Text {
                            text: root.wiredDevice ? (root.wiredDevice.name || "--") : "--"
                            color: Theme.text
                            font.family: Theme.monoFamily
                            font.pixelSize: 10
                        }
                    }

                    RowLayout {
                        visible: root.wiredDevice
                                 && (root.wiredDevice.address || "").length > 0
                        width: parent.width
                        spacing: 6

                        Text {
                            text: "IP address"
                            color: Theme.subtext
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                        }

                        Item { Layout.fillWidth: true; height: 1 }

                        Text {
                            text: root.wiredDevice ? (root.wiredDevice.address || "--") : "--"
                            color: Theme.text
                            font.family: Theme.monoFamily
                            font.pixelSize: 10
                        }
                    }

                    RowLayout {
                        visible: root.wiredDevice && root.wiredDevice.linkSpeed > 0
                        width: parent.width
                        spacing: 6

                        Text {
                            text: "Link speed"
                            color: Theme.subtext
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                        }

                        Item { Layout.fillWidth: true; height: 1 }

                        Text {
                            text: root.wiredDevice
                                  ? root.formatLinkSpeed(root.wiredDevice.linkSpeed) : "--"
                            color: Theme.text
                            font.family: Theme.monoFamily
                            font.pixelSize: 10
                        }
                    }
                }

                Rectangle {
                    visible: root.wiredDevice !== null
                    width: parent.width
                    height: 28
                    radius: 6
                    color: wiredAutoArea.containsMouse ? Theme.surfaceHover : Theme.surfaceAlt

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: 6

                        Text {
                            Layout.fillWidth: true
                            text: "Connect automatically"
                            color: Theme.subtext
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                        }

                        Text {
                            text: root.wiredDevice && root.wiredDevice.autoconnect ? "On" : "Off"
                            color: root.wiredDevice && root.wiredDevice.autoconnect
                                   ? Theme.green : Theme.muted
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                        }
                    }

                    MouseArea {
                        id: wiredAutoArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: {
                            if (root.wiredDevice)
                                root.wiredDevice.autoconnect = !root.wiredDevice.autoconnect
                        }
                    }
                }
            }
        }

        // Wi-Fi section
        Column {
            width: parent.width
            spacing: 6
            visible: root.page === "network" && Networking.wifiEnabled

            Rectangle {
                width: parent.width
                height: 30
                radius: 7
                color: wifiHeaderArea.containsMouse ? Theme.surfaceHover : Theme.surface

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 6

                    Text {
                        text: "Wi-Fi Networks"
                        color: Theme.subtext
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: root.connectedWifiLabel
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        elide: Text.ElideRight
                        horizontalAlignment: Text.AlignRight
                    }

                    Text {
                        text: root.showWifiNetworks ? "⌄" : "›"
                        color: Theme.subtext
                        font.pixelSize: 14
                    }
                }

                MouseArea {
                    id: wifiHeaderArea
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: root.showWifiNetworks = !root.showWifiNetworks
                }
            }

            Column {
                visible: root.showWifiNetworks
                width: parent.width
                spacing: 6

            RowLayout {
                width: parent.width
                spacing: 6

                Text {
                    Layout.fillWidth: true
                    text: "Available networks"
                    color: Theme.subtext
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                }

                Rectangle {
                    width: 52
                    height: 24
                    radius: 6
                    color: wifiScanArea.containsMouse ? Theme.surfaceHover : Theme.surface

                    Text {
                        anchors.centerIn: parent
                        text: "Scan"
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 10
                    }

                    MouseArea {
                        id: wifiScanArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: {
                            if (root.wifiDevice)
                                root.wifiDevice.scannerEnabled = true
                            wifiRescan.running = true
                        }
                    }
                }
            }

            // Forget network confirmation.
            Rectangle {
                visible: root.pendingForgetNetwork !== null
                width: parent.width
                height: forgetConfirmContent.implicitHeight + 20
                radius: 9
                color: Theme.surface
                border.width: 1
                border.color: Theme.red

                Column {
                    id: forgetConfirmContent
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 10
                    spacing: 8

                    Text {
                        width: parent.width
                        text: "Forget network \""
                              + (root.pendingForgetNetwork
                                 ? root.pendingForgetNetwork.name : "") + "\"?"
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        wrapMode: Text.Wrap
                    }

                    RowLayout {
                        width: parent.width
                        spacing: 6

                        Item { Layout.fillWidth: true; height: 1 }

                        Rectangle {
                            width: 60
                            height: 26
                            radius: 6
                            color: forgetCancelArea.containsMouse
                                   ? Theme.surfaceHover : Theme.surfaceAlt

                            Text {
                                anchors.centerIn: parent
                                text: "Cancel"
                                color: Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                            }

                            MouseArea {
                                id: forgetCancelArea
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: root.pendingForgetNetwork = null
                            }
                        }

                        Rectangle {
                            width: 68
                            height: 26
                            radius: 6
                            color: forgetConfirmArea.containsMouse
                                   ? Theme.red : Theme.surfaceAlt

                            Text {
                                anchors.centerIn: parent
                                text: "Forget"
                                color: forgetConfirmArea.containsMouse
                                       ? Theme.bg : Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                            }

                            MouseArea {
                                id: forgetConfirmArea
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: {
                                    const net = root.pendingForgetNetwork
                                    root.pendingForgetNetwork = null
                                    if (!net) return
                                    if (root.promptNetwork === net) {
                                        root.promptNetwork = null
                                        root.pskText = ""
                                        root.networkError = ""
                                    }
                                    net.forget()
                                }
                            }
                        }
                    }
                }
            }

            // Password prompt for secured networks.
            Rectangle {
                visible: root.promptNetwork !== null
                width: parent.width
                height: promptColumn.implicitHeight + 20
                radius: 9
                color: Theme.surface

                Column {
                    id: promptColumn
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 10
                    spacing: 6

                    Text {
                        text: "Password for " + (root.promptNetwork ? root.promptNetwork.name : "")
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                    }

                    Rectangle {
                        width: parent.width
                        height: 32
                        radius: 6
                        color: Theme.bg
                        border.width: 1
                        border.color: pskInput.activeFocus ? Theme.blue : Theme.surfaceAlt

                        TextInput {
                            id: pskInput
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            verticalAlignment: TextInput.AlignVCenter
                            echoMode: TextInput.Password
                            color: Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            text: root.pskText
                            onTextChanged: root.pskText = text
                            onAccepted: root.connectPrompted()
                        }
                    }

                    Text {
                        text: root.networkError
                        color: Theme.red
                        font.family: Theme.fontFamily
                        font.pixelSize: 10
                        visible: text !== ""
                    }

                    Row {
                        spacing: 6
                        Rectangle {
                            width: 60
                            height: 26
                            radius: 6
                            color: connectBtn.containsMouse ? Theme.blue : Theme.surfaceAlt
                            Text {
                                anchors.centerIn: parent
                                text: "Connect"
                                color: Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                            }
                            MouseArea {
                                id: connectBtn
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: root.connectPrompted()
                            }
                        }
                        Rectangle {
                            width: 52
                            height: 26
                            radius: 6
                            color: cancelBtn.containsMouse ? Theme.surfaceHover : "transparent"
                            Text {
                                anchors.centerIn: parent
                                text: "Cancel"
                                color: Theme.subtext
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                            }
                            MouseArea {
                                id: cancelBtn
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: {
                                    root.promptNetwork = null
                                    root.pskText = ""
                                    root.networkError = ""
                                }
                            }
                        }
                    }
                }
            }

            Column {
                width: parent.width
                spacing: 3

                Repeater {
                    model: root.wifiNetworks

                    Rectangle {
                        id: netRow
                        required property var modelData
                        width: parent.width
                        height: 34
                        radius: 7
                        color: modelData.connected ? Theme.surfaceAlt
                             : netArea.containsMouse ? Theme.surface : "transparent"

                        MouseArea {
                            id: netArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: root.selectNetwork(netRow.modelData)
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            spacing: 6

                            Text {
                                Layout.alignment: Qt.AlignVCenter
                                Layout.preferredWidth: 16
                                horizontalAlignment: Text.AlignHCenter
                                text: netRow.modelData.security === WifiSecurityType.Open
                                      || netRow.modelData.security === WifiSecurityType.Owe
                                      ? "" : ""
                                color: netRow.modelData.connected ? Theme.blue : Theme.subtext
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                Layout.alignment: Qt.AlignVCenter
                                text: netRow.modelData.name
                                color: Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                elide: Text.ElideRight
                            }

                            Text {
                                visible: netRow.modelData.connected
                                Layout.alignment: Qt.AlignVCenter
                                text: "connected"
                                color: Theme.blue
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                            }

                            Rectangle {
                                visible: netRow.modelData.known
                                Layout.alignment: Qt.AlignVCenter
                                width: 38
                                height: 22
                                radius: 5
                                color: netForgetArea.containsMouse
                                       ? Theme.surfaceHover : "transparent"

                                Text {
                                    anchors.centerIn: parent
                                    text: "Forget"
                                    color: netForgetArea.containsMouse
                                           ? Theme.text : Theme.muted
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 9
                                }

                                MouseArea {
                                    id: netForgetArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: root.pendingForgetNetwork = netRow.modelData
                                }
                            }

                            Text {
                                Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                                Layout.preferredWidth: 30
                                horizontalAlignment: Text.AlignRight
                                text: Math.round((netRow.modelData.signalStrength || 0) * 100) + "%"
                                color: Theme.muted
                                font.family: Theme.monoFamily
                                font.pixelSize: 10
                            }
                        }
                    }
                }
            }
            }
        }

        Text {
            visible: root.page === "network" && !Networking.wifiEnabled
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: "Wi-Fi is off"
            color: Theme.muted
            font.family: Theme.fontFamily
            font.pixelSize: 11
        }
                }
            }
        }
    }

    function selectNetwork(network) {
        if (!network) return
        root.networkError = ""
        root.pskText = ""
        if (network.connected) {
            network.disconnect()
            return
        }
        if (network.known || network.security === WifiSecurityType.Open
                || network.security === WifiSecurityType.Owe) {
            network.connect()
            return
        }
        root.promptNetwork = network
    }

    function connectPrompted() {
        if (!root.promptNetwork) return
        if (root.pskText.length === 0) {
            root.networkError = "Enter a password"
            return
        }
        root.promptNetwork.connectWithPsk(root.pskText)
        root.promptNetwork = null
        root.pskText = ""
    }
}
