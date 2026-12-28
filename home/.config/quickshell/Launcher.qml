import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

PanelWindow {
    id: root
    property bool open: false
    signal closeRequested()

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
    WlrLayershell.namespace: "quickshell-launcher"
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    property string query: ""
    property int selectedIndex: 0
    property var launchStats: ({})
    property var fileResults: []
    property bool fileSearching: false
    property string fileSearchTerm: ""
    property var actionEntry: null
    property int actionIndex: 0
    property var allEntries: DesktopEntries.applications.values
        .filter(e => !e.noDisplay && e.name && e.name.length > 0)
        .sort((a, b) => a.name.localeCompare(b.name))

    readonly property var emojiData: [
        { e: "😀", n: "grinning face", k: "smile happy joy" },
        { e: "😂", n: "face with tears of joy", k: "laugh lol funny" },
        { e: "🥹", n: "holding back tears", k: "sad happy emotional" },
        { e: "😊", n: "smiling face with smiling eyes", k: "happy blush" },
        { e: "😍", n: "smiling face with heart-eyes", k: "love crush" },
        { e: "😘", n: "face blowing a kiss", k: "love kiss" },
        { e: "😎", n: "smiling face with sunglasses", k: "cool" },
        { e: "🤔", n: "thinking face", k: "hmm think" },
        { e: "😅", n: "grinning face with sweat", k: "phew nervous" },
        { e: "😭", n: "loudly crying face", k: "sad cry" },
        { e: "😡", n: "pouting face", k: "angry mad" },
        { e: "🥳", n: "partying face", k: "party celebrate" },
        { e: "🤯", n: "exploding head", k: "mind blown" },
        { e: "😴", n: "sleeping face", k: "sleep tired" },
        { e: "🤖", n: "robot", k: "bot ai" },
        { e: "👻", n: "ghost", k: "halloween boo" },
        { e: "💀", n: "skull", k: "dead" },
        { e: "👍", n: "thumbs up", k: "yes ok approve" },
        { e: "👎", n: "thumbs down", k: "no disapprove" },
        { e: "👏", n: "clapping hands", k: "applause" },
        { e: "🙌", n: "raising hands", k: "celebrate" },
        { e: "🙏", n: "folded hands", k: "please thanks pray" },
        { e: "👌", n: "ok hand", k: "perfect" },
        { e: "✌️", n: "victory hand", k: "peace" },
        { e: "🤝", n: "handshake", k: "deal agree" },
        { e: "❤️", n: "red heart", k: "love" },
        { e: "🧡", n: "orange heart", k: "love" },
        { e: "💛", n: "yellow heart", k: "love" },
        { e: "💚", n: "green heart", k: "love" },
        { e: "💙", n: "blue heart", k: "love" },
        { e: "💜", n: "purple heart", k: "love" },
        { e: "🖤", n: "black heart", k: "love" },
        { e: "💔", n: "broken heart", k: "heartbreak sad" },
        { e: "💯", n: "hundred points", k: "100 perfect" },
        { e: "🔥", n: "fire", k: "lit hot" },
        { e: "✨", n: "sparkles", k: "shiny magic" },
        { e: "🎉", n: "party popper", k: "celebrate" },
        { e: "🎊", n: "confetti ball", k: "celebrate" },
        { e: "🎁", n: "wrapped gift", k: "present" },
        { e: "⭐", n: "star", k: "favorite" },
        { e: "🌟", n: "glowing star", k: "favorite" },
        { e: "✅", n: "check mark button", k: "done yes complete" },
        { e: "❌", n: "cross mark", k: "no wrong" },
        { e: "⚠️", n: "warning", k: "caution alert" },
        { e: "❓", n: "question mark", k: "help" },
        { e: "❗", n: "exclamation mark", k: "important" },
        { e: "💡", n: "light bulb", k: "idea" },
        { e: "🔧", n: "wrench", k: "fix tool" },
        { e: "🔨", n: "hammer", k: "build tool" },
        { e: "⚙️", n: "gear", k: "settings" },
        { e: "🖥️", n: "desktop computer", k: "pc monitor" },
        { e: "💻", n: "laptop", k: "computer" },
        { e: "⌨️", n: "keyboard", k: "type" },
        { e: "🖱️", n: "computer mouse", k: "click" },
        { e: "📱", n: "mobile phone", k: "phone" },
        { e: "🎧", n: "headphone", k: "music audio" },
        { e: "🎵", n: "musical note", k: "music" },
        { e: "🎶", n: "musical notes", k: "music" },
        { e: "📷", n: "camera", k: "photo" },
        { e: "📸", n: "camera with flash", k: "photo" },
        { e: "📁", n: "file folder", k: "directory" },
        { e: "📄", n: "page facing up", k: "document file" },
        { e: "📝", n: "memo", k: "note write" },
        { e: "📌", n: "pushpin", k: "pin" },
        { e: "🔗", n: "link", k: "url chain" },
        { e: "🔒", n: "locked", k: "lock secure" },
        { e: "🔓", n: "unlocked", k: "unlock" },
        { e: "🔑", n: "key", k: "password" },
        { e: "🔍", n: "magnifying glass tilted left", k: "search" },
        { e: "🚀", n: "rocket", k: "launch fast" },
        { e: "🎯", n: "direct hit", k: "target" },
        { e: "🏆", n: "trophy", k: "win award" },
        { e: "☕", n: "hot beverage", k: "coffee tea" },
        { e: "🍕", n: "pizza", k: "food" },
        { e: "🍎", n: "red apple", k: "fruit food" },
        { e: "🌙", n: "crescent moon", k: "night sleep" },
        { e: "☀️", n: "sun", k: "sunny day" },
        { e: "⛅", n: "sun behind cloud", k: "weather" },
        { e: "🌧️", n: "cloud with rain", k: "weather rain" },
        { e: "❄️", n: "snowflake", k: "cold snow" },
        { e: "🐧", n: "penguin", k: "linux" },
        { e: "🐱", n: "cat face", k: "kitty" },
        { e: "🐶", n: "dog face", k: "puppy" }
    ]

    readonly property var resultsModel: {
        const raw = root.query.trim()
        const q = raw.toLowerCase()

        if (raw.startsWith(">")) {
            const cmd = raw.slice(1).trim()
            if (cmd === "") return []
            return [{
                kind: "command",
                command: cmd,
                name: cmd,
                comment: "Run command in shell",
                icon: "utilities-terminal"
            }]
        }

        if (raw.startsWith("=")) {
            const expr = raw.slice(1).trim()
            if (expr === "") return []
            try {
                const value = root.evaluateExpression(expr)
                if (typeof value !== "number" || !isFinite(value)) return []
                const text = root.formatNumber(value)
                return [{
                    kind: "calc",
                    value: text,
                    name: text,
                    comment: "= " + expr + " · Enter to copy",
                    icon: "accessories-calculator"
                }]
            } catch (e) {
                return []
            }
        }

        if (raw.startsWith("?")) {
            const term = raw.slice(1).trim()
            if (term === "") return []
            const url = "https://duckduckgo.com/?q=" + encodeURIComponent(term)
            return [{
                kind: "web",
                url: url,
                name: "Search the web for \"" + term + "\"",
                comment: "DuckDuckGo · Enter to open in browser",
                icon: "web-browser"
            }]
        }

        if (raw.startsWith("/")) {
            return root.fileResults
        }

        if (raw.startsWith(":")) {
            const term = raw.slice(1).trim().toLowerCase()
            if (term === "")
                return root.emojiData.slice(0, 40).map(root.emojiResult)
            const matches = root.emojiData.filter(item =>
                (item.n + " " + item.k).toLowerCase().indexOf(term) >= 0)
            return matches.slice(0, 40).map(root.emojiResult)
        }

        if (/^https?:\/\//i.test(raw)) {
            return [{
                kind: "url",
                url: raw,
                name: "Open " + raw,
                comment: "Open URL in browser",
                icon: "web-browser"
            }]
        }

        if (/^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}(\/\S*)?$/.test(raw)) {
            const url = "https://" + raw
            return [{
                kind: "url",
                url: url,
                name: "Open " + raw,
                comment: "Open URL in browser",
                icon: "web-browser"
            }]
        }

        if (q === "") {
            const arr = root.allEntries.slice()
            arr.sort((a, b) => {
                const fa = root.frecency(a.id)
                const fb = root.frecency(b.id)
                if (fa !== fb) return fb - fa
                return a.name.localeCompare(b.name)
            })
            return arr.map(e => root.appResult(e))
        }

        const scored = []
        for (const entry of root.allEntries) {
            const score = root.entryScore(entry, q)
            if (score >= 0) scored.push({ entry, score })
        }
        scored.sort((a, b) => {
            const sa = a.score + root.frecency(a.entry.id)
            const sb = b.score + root.frecency(b.entry.id)
            if (sa !== sb) return sb - sa
            return a.entry.name.localeCompare(b.entry.name)
        })
        return scored.map(s => root.appResult(s.entry))
    }

    Process {
        id: fileSearch
        workingDirectory: Quickshell.env("HOME")
        command: ["fd"]
        stdout: StdioCollector {
            id: fileSearchOut
            waitForEnd: true
            onStreamFinished: {
                const term = root.query.startsWith("/")
                        ? root.query.trim().slice(1).trim() : ""
                if (term !== root.fileSearchTerm) return
                root.fileSearching = false
                const home = Quickshell.env("HOME")
                const lines = fileSearchOut.text.trim()
                    .split(/\r?\n/)
                    .filter(line => line.length > 0)
                root.fileResults = lines.map(rel => {
                    const full = rel.startsWith("/") ? rel : home + "/" + rel
                    const short = full.startsWith(home + "/")
                            ? "~/" + full.slice(home.length + 1) : full
                    return {
                        kind: "file",
                        path: full,
                        name: rel.split("/").pop(),
                        comment: short,
                        icon: "text-x-generic"
                    }
                })
            }
        }
    }

    Timer {
        id: fileSearchTimer
        interval: 150
        repeat: false
        onTriggered: root.runFileSearch()
    }

    FileView {
        id: historyFile
        path: Quickshell.statePath("launcher-history.json")
        blockLoading: true
        printErrors: false
        onLoaded: {
            const txt = historyFile.text().trim()
            if (txt === "") return
            try {
                const data = JSON.parse(txt)
                if (data && typeof data === "object") root.launchStats = data
            } catch (e) {
                // Ignore a corrupted history file.
            }
        }
    }

    function appResult(entry) {
        return {
            kind: "app",
            entry: entry,
            name: entry.name,
            comment: entry.comment || entry.genericName || "",
            icon: entry.icon || ""
        }
    }

    function emojiResult(item) {
        return {
            kind: "emoji",
            emoji: item.e,
            name: item.e + "  " + item.n,
            comment: "Copy emoji",
            icon: ""
        }
    }

    function formatNumber(value) {
        if (!isFinite(value)) return "undefined"
        const rounded = Math.round(value * 1e10) / 1e10
        if (Number.isInteger(rounded)) return String(rounded)
        return String(parseFloat(rounded.toPrecision(12)))
    }

    function evaluateExpression(input) {
        let s = String(input)
            .replace(/×/g, "*")
            .replace(/÷/g, "/")
            .replace(/−/g, "-")
        let pos = 0

        function skipWs() {
            while (pos < s.length && /\s/.test(s.charAt(pos))) pos++
        }

        function parseExpression() {
            let value = parseTerm()
            skipWs()
            while (pos < s.length
                   && (s.charAt(pos) === "+" || s.charAt(pos) === "-")) {
                const op = s.charAt(pos++)
                const rhs = parseTerm()
                value = op === "+" ? value + rhs : value - rhs
                skipWs()
            }
            return value
        }

        function parseTerm() {
            let value = parsePower()
            skipWs()
            while (pos < s.length
                   && (s.charAt(pos) === "*" || s.charAt(pos) === "/"
                       || s.charAt(pos) === "%")) {
                const op = s.charAt(pos++)
                const rhs = parsePower()
                if (op === "*") value *= rhs
                else if (op === "/") {
                    if (rhs === 0) throw new Error("division by zero")
                    value /= rhs
                } else {
                    if (rhs === 0) throw new Error("division by zero")
                    value %= rhs
                }
                skipWs()
            }
            return value
        }

        function parsePower() {
            const base = parseUnary()
            skipWs()
            if (pos < s.length && s.charAt(pos) === "^") {
                pos++
                return Math.pow(base, parsePower())
            }
            return base
        }

        function parseUnary() {
            skipWs()
            if (pos < s.length
                    && (s.charAt(pos) === "+" || s.charAt(pos) === "-")) {
                const op = s.charAt(pos++)
                const value = parseUnary()
                return op === "-" ? -value : value
            }
            return parsePrimary()
        }

        function parsePrimary() {
            skipWs()
            if (pos >= s.length) throw new Error("incomplete")
            const ch = s.charAt(pos)
            if (ch === "(") {
                pos++
                const value = parseExpression()
                skipWs()
                if (s.charAt(pos) !== ")") throw new Error("missing )")
                pos++
                return value
            }
            const rest = s.slice(pos).toLowerCase()
            const constants = { pi: Math.PI, tau: Math.PI * 2, e: Math.E }
            for (const name in constants) {
                if (rest.indexOf(name) === 0
                        && !/[a-z0-9_]/.test(rest.charAt(name.length))) {
                    pos += name.length
                    return constants[name]
                }
            }
            const funcs = {
                sqrt: Math.sqrt,
                sin: Math.sin,
                cos: Math.cos,
                tan: Math.tan,
                abs: Math.abs,
                log: Math.log10,
                ln: Math.log,
                round: Math.round,
                floor: Math.floor,
                ceil: Math.ceil
            }
            for (const name in funcs) {
                if (rest.indexOf(name + "(") === 0) {
                    pos += name.length
                    const value = parsePrimary()
                    return funcs[name](value)
                }
            }
            const m = rest.match(/^(\d+(?:\.\d*)?|\.\d+)/)
            if (m) {
                pos += m[1].length
                return parseFloat(m[1])
            }
            throw new Error("invalid")
        }

        const result = parseExpression()
        skipWs()
        if (pos < s.length) throw new Error("invalid")
        if (typeof result !== "number" || !isFinite(result))
            throw new Error("undefined")
        return result
    }

    function emptyMessage() {
        const raw = root.query.trim()
        if (raw.startsWith(">")) return "Type a command after >"
        if (raw.startsWith("=")) {
            return raw.length <= 1
                    ? "Type an expression after ="
                    : "Invalid expression"
        }
        if (raw.startsWith("?")) {
            return raw.length <= 1 ? "Type a web search after ?" : ""
        }
        if (raw.startsWith("/")) {
            if (raw.length <= 1) return "Type a filename after /"
            return root.fileSearching ? "Searching files…" : "No files found"
        }
        if (raw.startsWith(":")) {
            return raw.length <= 1
                    ? "Type an emoji name after :"
                    : "No matching emoji"
        }
        return "No applications found"
    }

    function scheduleFileSearch() {
        const raw = root.query
        if (raw.startsWith("/")) {
            const term = raw.slice(1).trim()
            if (term.length === 0) {
                fileSearchTimer.stop()
                root.fileSearching = false
                root.fileSearchTerm = ""
                root.fileResults = []
                return
            }
            root.fileSearchTerm = term
            root.fileSearching = true
            root.fileResults = []
            fileSearchTimer.restart()
        } else {
            fileSearchTimer.stop()
            root.fileSearching = false
            root.fileSearchTerm = ""
            root.fileResults = []
        }
    }

    function runFileSearch() {
        const term = root.fileSearchTerm
        if (term === "") return
        fileSearch.command = [
            "fd", "--hidden", "--color", "never", "--max-results", "20",
            "--type", "f", "--type", "d", "--fixed-strings", "--ignore-case",
            "--exclude", ".git", "--exclude", ".cache",
            "--exclude", "node_modules", "--exclude", ".local",
            "--exclude", ".mozilla", "--exclude", ".config/BraveSoftware",
            "--exclude", ".config/chromium", "--exclude", ".steam",
            term
        ]
        fileSearch.running = true
    }

    function openActionMenu(entry) {
        if (!entry || !entry.actions || entry.actions.length === 0) return
        root.actionEntry = entry
        root.actionIndex = 0
        searchInput.forceActiveFocus()
    }

    function closeActionMenu() {
        root.actionEntry = null
        root.actionIndex = 0
    }

    readonly property var actionItems: {
        const entry = root.actionEntry
        if (!entry) return []
        const items = [{
            kind: "app-open",
            entry: entry,
            name: "Open",
            comment: "Launch " + entry.name,
            icon: entry.icon || ""
        }]
        if (entry.actions) {
            for (const action of entry.actions) {
                items.push({
                    kind: "desktop-action",
                    entry: entry,
                    action: action,
                    name: action.name || action.id,
                    comment: "Action",
                    icon: action.icon || entry.icon || ""
                })
            }
        }
        return items
    }

    function moveActionSelection(delta) {
        const n = root.actionItems.length
        if (n === 0) return
        root.actionIndex = (root.actionIndex + delta + n) % n
    }

    function launchAction(item) {
        if (!item) return
        root.actionEntry = null
        root.actionIndex = 0
        root.closeRequested()
        if (item.kind === "desktop-action" && item.action) {
            if (item.entry) root.recordLaunch(item.entry)
            item.action.execute()
        } else if (item.entry) {
            root.recordLaunch(item.entry)
            item.entry.execute()
        }
    }

    function fuzzyScore(needle, haystack) {
        if (!needle || !haystack) return -1
        let idx = 0
        let last = -2
        let score = 0
        for (let i = 0; i < needle.length; i++) {
            const pos = haystack.indexOf(needle.charAt(i), idx)
            if (pos < 0) return -1
            if (pos === 0) score += 14
            else if (/[\s._\-\/]/.test(haystack.charAt(pos - 1))) score += 8
            if (pos === last + 1) score += 5
            last = pos
            idx = pos + 1
        }
        return score - Math.min(8, Math.floor(haystack.length / 24))
    }

    function entryScore(entry, query) {
        const fields = [
            (entry.name || "").toLowerCase(),
            (entry.genericName || "").toLowerCase(),
            (entry.id || "").toLowerCase(),
            (entry.keywords || []).join(" ").toLowerCase(),
            (entry.comment || "").toLowerCase()
        ]
        let best = -1
        for (let i = 0; i < fields.length; i++) {
            const s = fuzzyScore(query, fields[i])
            if (s < 0) continue
            const weighted = s + (i === 0 ? 20 : i === 1 ? 6 : i === 2 ? 4 : 0)
            if (weighted > best) best = weighted
        }
        return best
    }

    function frecency(id) {
        const stat = root.launchStats[id]
        if (!stat) return 0
        const ageDays = (Date.now() - (stat.lastUsed || 0)) / 86400000
        const recency = ageDays < 1 ? 6 : ageDays < 7 ? 4 : ageDays < 30 ? 2 : 1
        return Math.min(30, (stat.count || 1) * recency)
    }

    function recordLaunch(entry) {
        const id = entry.id
        const prev = root.launchStats[id] || { count: 0, lastUsed: 0 }
        const next = {}
        for (const key in root.launchStats) next[key] = root.launchStats[key]
        next[id] = {
            count: (prev.count || 0) + 1,
            lastUsed: Date.now()
        }
        root.launchStats = next
        historyFile.setText(JSON.stringify(root.launchStats))
    }

    function reset() {
        root.query = ""
        root.selectedIndex = 0
        root.fileSearchTerm = ""
        root.fileSearching = false
        root.fileResults = []
        root.actionEntry = null
        root.actionIndex = 0
        searchInput.forceActiveFocus()
    }

    function launch(result) {
        if (!result) return
        root.actionEntry = null
        root.actionIndex = 0
        root.closeRequested()
        if (result.kind === "command") {
            Quickshell.execDetached(["sh", "-c", result.command])
        } else if (result.kind === "calc") {
            Quickshell.execDetached(
                ["sh", "-c", "exec wl-copy -- \"$1\"", "sh", result.value])
        } else if (result.kind === "emoji") {
            Quickshell.execDetached(
                ["sh", "-c", "exec wl-copy -- \"$1\"", "sh", result.emoji])
        } else if (result.kind === "web" || result.kind === "url") {
            Quickshell.execDetached(["xdg-open", result.url])
        } else if (result.kind === "file") {
            Quickshell.execDetached(["xdg-open", result.path])
        } else if (result.entry) {
            root.recordLaunch(result.entry)
            result.entry.execute()
        }
    }

    function moveSelection(delta) {
        const n = root.resultsModel.length
        if (n === 0) return
        root.selectedIndex = (root.selectedIndex + delta + n) % n
    }

    onOpenChanged: {
        if (open) {
            reset()
            focusTimer.restart()
        }
    }

    Timer {
        id: focusTimer
        interval: 50
        repeat: false
        onTriggered: searchInput.forceActiveFocus()
    }

    Rectangle {
        anchors.fill: parent
        color: "#aa000000"

        MouseArea {
            anchors.fill: parent
            onClicked: root.closeRequested()
        }
    }

    Rectangle {
        id: panel
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: 120
        width: Math.min(680, parent.width - 64)
        height: Math.min(500, parent.height - 200)
        radius: 14
        color: Theme.bgPanel
        border.width: 1
        border.color: Theme.border

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onWheel: wheel => wheel.accepted = true
        }

        Column {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12

            Rectangle {
                width: parent.width
                height: 44
                radius: 9
                color: Theme.surface
                border.width: 1
                border.color: searchInput.activeFocus ? Theme.blue : Theme.surfaceAlt

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 8

                    Text {
                        text: "󰍉"
                        color: Theme.cyan
                        font.family: Theme.fontFamily
                        font.pixelSize: 18
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    TextInput {
                        id: searchInput
                        width: parent.width - 40
                        height: parent.height
                        verticalAlignment: TextInput.AlignVCenter
                        color: Theme.text
                        selectionColor: Theme.blue
                        selectedTextColor: Theme.bg
                        font.family: Theme.fontFamily
                        font.pixelSize: 14
                        clip: true
                        focus: true
                        text: root.query
                        onTextChanged: {
                            if (root.query !== text) root.query = text
                            if (root.actionEntry !== null) root.closeActionMenu()
                            root.selectedIndex = 0
                            root.scheduleFileSearch()
                        }
                        onAccepted: root.launch(root.resultsModel[root.selectedIndex])

                        Keys.onPressed: event => {
                            if (root.actionEntry !== null) {
                                if (event.key === Qt.Key_Escape
                                        || event.key === Qt.Key_Left) {
                                    root.closeActionMenu()
                                    event.accepted = true
                                } else if (event.key === Qt.Key_Down
                                           || (event.key === Qt.Key_Tab
                                               && !(event.modifiers & Qt.ShiftModifier))) {
                                    root.moveActionSelection(1)
                                    event.accepted = true
                                } else if (event.key === Qt.Key_Up
                                           || (event.key === Qt.Key_Tab
                                               && (event.modifiers & Qt.ShiftModifier))) {
                                    root.moveActionSelection(-1)
                                    event.accepted = true
                                } else if (event.key === Qt.Key_Return
                                           || event.key === Qt.Key_Enter) {
                                    root.launchAction(root.actionItems[root.actionIndex])
                                    event.accepted = true
                                } else if (!(event.modifiers & (Qt.ControlModifier
                                                                | Qt.AltModifier
                                                                | Qt.MetaModifier))
                                           && event.text.length > 0) {
                                    root.closeActionMenu()
                                }
                                return
                            }
                            if (event.key === Qt.Key_Escape) {
                                root.closeRequested()
                                event.accepted = true
                            } else if (event.key === Qt.Key_Down
                                       || (event.key === Qt.Key_Tab && !(event.modifiers & Qt.ShiftModifier))) {
                                root.moveSelection(1)
                                event.accepted = true
                            } else if (event.key === Qt.Key_Up
                                       || (event.key === Qt.Key_Tab && (event.modifiers & Qt.ShiftModifier))) {
                                root.moveSelection(-1)
                                event.accepted = true
                            } else if (event.key === Qt.Key_PageDown) {
                                root.moveSelection(5)
                                event.accepted = true
                            } else if (event.key === Qt.Key_PageUp) {
                                root.moveSelection(-5)
                                event.accepted = true
                            } else if (event.key === Qt.Key_Right) {
                                const sel = root.resultsModel[root.selectedIndex]
                                if (sel && sel.entry && sel.entry.actions
                                        && sel.entry.actions.length > 0) {
                                    root.openActionMenu(sel.entry)
                                    event.accepted = true
                                }
                            } else if (event.key === Qt.Key_Return
                                       || event.key === Qt.Key_Enter) {
                                const sel = root.resultsModel[root.selectedIndex]
                                if ((event.modifiers & Qt.ControlModifier)
                                        && sel && sel.entry && sel.entry.actions
                                        && sel.entry.actions.length > 0) {
                                    root.openActionMenu(sel.entry)
                                } else {
                                    root.launch(sel)
                                }
                                event.accepted = true
                            }
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Search apps · > cmd · = math · ? web · / files · : emoji"
                            color: Theme.muted
                            font.family: Theme.fontFamily
                            font.pixelSize: 14
                            visible: searchInput.text === ""
                        }
                    }
                }
            }

            ListView {
                id: results
                width: parent.width
                height: parent.height - 44 - 12
                clip: true
                spacing: 4
                model: root.resultsModel
                currentIndex: root.selectedIndex
                onCurrentIndexChanged: {
                    if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
                }

                delegate: Rectangle {
                    id: row
                    required property var modelData
                    required property int index

                    width: results.width
                    height: 48
                    radius: 8
                    color: index === root.selectedIndex ? Theme.blue
                         : rowArea.containsMouse ? Theme.surfaceAlt
                         : "transparent"

                    Row {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 12

                        Item {
                            width: 28
                            height: 28
                            anchors.verticalCenter: parent.verticalCenter

                            Image {
                                anchors.fill: parent
                                visible: row.modelData.kind !== "emoji"
                                source: {
                                    const icon = row.modelData.icon
                                    if (!icon) return ""
                                    return icon.startsWith("/") ? "file://" + icon : Quickshell.iconPath(icon, true)
                                }
                                sourceSize.width: 28
                                sourceSize.height: 28
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                            }

                            Text {
                                anchors.centerIn: parent
                                visible: row.modelData.kind === "emoji"
                                text: row.modelData.kind === "emoji" ? row.modelData.emoji : ""
                                font.family: "Noto Color Emoji"
                                font.pixelSize: 21
                            }
                        }

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 40
                            spacing: 1

                            Text {
                                text: row.modelData.name
                                color: row.index === root.selectedIndex ? Theme.bg : Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: row.modelData.kind === "emoji" ? 15 : 14
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                                width: parent.width
                            }

                            Text {
                                text: row.modelData.comment || ""
                                color: row.index === root.selectedIndex ? Theme.bg : Theme.subtext
                                opacity: row.index === root.selectedIndex ? 0.75 : 1
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                elide: Text.ElideRight
                                width: parent.width
                                visible: text !== ""
                            }
                        }
                    }

                    Text {
                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !!(row.modelData.entry && row.modelData.entry.actions
                                 && row.modelData.entry.actions.length > 0)
                        text: "⋯"
                        color: row.index === root.selectedIndex ? Theme.bg : Theme.muted
                        font.family: Theme.fontFamily
                        font.pixelSize: 14
                    }

                    MouseArea {
                        id: rowArea
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onEntered: root.selectedIndex = row.index
                        onClicked: mouse => {
                            if (mouse.button === Qt.RightButton) {
                                if (row.modelData.entry && row.modelData.entry.actions
                                        && row.modelData.entry.actions.length > 0)
                                    root.openActionMenu(row.modelData.entry)
                            } else {
                                root.launch(row.modelData)
                            }
                        }
                    }
                }
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: root.resultsModel.length === 0
                text: root.emptyMessage()
                color: Theme.muted
                font.family: Theme.fontFamily
                font.pixelSize: 13
                y: 120
            }
        }

        // Desktop actions menu
        Rectangle {
            id: actionMenu
            visible: root.actionEntry !== null
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.top: parent.top
            anchors.topMargin: 74
            width: Math.min(250, parent.width - 24)
            height: Math.min(actionMenuColumn.implicitHeight + 20, parent.height - 86)
            radius: 10
            color: Theme.bgPanel
            border.width: 1
            border.color: Theme.border
            z: 10

            Column {
                id: actionMenuColumn
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 10
                spacing: 4

                Text {
                    text: root.actionEntry ? root.actionEntry.name : ""
                    color: Theme.subtext
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    elide: Text.ElideRight
                    width: parent.width
                }

                Repeater {
                    model: root.actionItems

                    Rectangle {
                        id: actionRow
                        required property var modelData
                        required property int index
                        width: parent.width
                        height: 34
                        radius: 6
                        color: index === root.actionIndex ? Theme.blue
                             : actionRowArea.containsMouse ? Theme.surfaceAlt
                             : "transparent"

                        Row {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            spacing: 8

                            Image {
                                width: 18
                                height: 18
                                anchors.verticalCenter: parent.verticalCenter
                                source: {
                                    const icon = actionRow.modelData.icon
                                    if (!icon) return ""
                                    return icon.startsWith("/") ? "file://" + icon : Quickshell.iconPath(icon, true)
                                }
                                sourceSize.width: 18
                                sourceSize.height: 18
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 34
                                text: actionRow.modelData.name
                                color: actionRow.index === root.actionIndex
                                       ? Theme.bg : Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                elide: Text.ElideRight
                            }
                        }

                        MouseArea {
                            id: actionRowArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onEntered: root.actionIndex = actionRow.index
                            onClicked: root.launchAction(actionRow.modelData)
                        }
                    }
                }
            }
        }
    }
}
