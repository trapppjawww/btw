import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Notifications

Scope {
    id: root

    property var items: []
    property var history: []
    property int nextHistoryId: 1
    property bool doNotDisturb: false
    property bool historyOpen: false
    property bool stateReady: false
    property var appRules: ({})
    property bool showRules: false
    property string appRuleInput: ""

    signal closeHistoryRequested()
    signal dndToggled()

    readonly property var appRuleList: {
        const arr = []
        for (const name in root.appRules) {
            const mode = root.appRules[name]
            if (mode === "silent" || mode === "block")
                arr.push({ name: name, mode: mode })
        }
        arr.sort((a, b) => a.name.localeCompare(b.name))
        return arr
    }

    FileView {
        id: historyStateFile
        path: Quickshell.statePath("notifications-state.json")
        blockLoading: true
        printErrors: false
        onLoaded: {
            try {
                const data = JSON.parse(historyStateFile.text())
                if (data && Array.isArray(data.history)) root.history = data.history
                if (data && typeof data.nextHistoryId === "number")
                    root.nextHistoryId = data.nextHistoryId
                if (data && data.appRules && typeof data.appRules === "object") {
                    const clean = {}
                    for (const name in data.appRules) {
                        const mode = data.appRules[name]
                        if (mode === "silent" || mode === "block")
                            clean[name] = mode
                    }
                    root.appRules = clean
                }
            } catch (e) {
                // Ignore corrupted notification history.
            }
            root.stateReady = true
        }
        onLoadFailed: root.stateReady = true
    }

    function saveHistoryState() {
        if (!root.stateReady) return
        historyStateFile.setText(JSON.stringify({
            history: root.history,
            nextHistoryId: root.nextHistoryId,
            appRules: root.appRules
        }))
    }

    onHistoryChanged: root.saveHistoryState()
    onNextHistoryIdChanged: root.saveHistoryState()
    onAppRulesChanged: root.saveHistoryState()

    function iconSource(icon) {
        if (!icon) return ""
        if (icon.startsWith("image://") || icon.startsWith("file://"))
            return icon
        return icon.startsWith("/") ? "file://" + icon : Quickshell.iconPath(icon, true)
    }

    function setAppRule(appName, mode) {
        if (!appName) return
        const next = {}
        for (const name in root.appRules) {
            if (name !== appName)
                next[name] = root.appRules[name]
        }
        if (mode === "silent" || mode === "block")
            next[appName] = mode
        root.appRules = next
    }

    function toggleAppMute(appName) {
        if (!appName) return
        if (root.appRules[appName])
            root.setAppRule(appName, "")
        else
            root.setAppRule(appName, "silent")
    }

    function addRuleFromInput() {
        const name = root.appRuleInput.trim()
        if (name.length === 0) return
        root.setAppRule(name, "silent")
        root.appRuleInput = ""
    }

    function addNotification(notification) {
        notification.tracked = true

        const appName = notification.appName || "Notification"
        const rule = root.appRules[appName] || ""
        const entry = {
            id: root.nextHistoryId++,
            appName: appName,
            appIcon: notification.appIcon || "",
            summary: notification.summary || "",
            body: notification.body || "",
            urgency: notification.urgency,
            time: Qt.formatDateTime(new Date(), "HH:mm")
        }
        if (rule !== "block")
            root.history = [entry].concat(root.history).slice(0, 50)

        if (root.doNotDisturb || root.historyOpen || rule !== "") {
            notification.dismiss()
            return
        }

        const next = [notification].concat(root.items)
        root.items = next.slice(0, 6)
        notification.closed.connect(() => removeNotification(notification))
    }

    function removeNotification(notification) {
        root.items = root.items.filter(item => item !== notification)
    }

    function removeHistoryEntry(id) {
        root.history = root.history.filter(entry => entry.id !== id)
    }

    function clearHistory() {
        root.history = []
    }

    onDoNotDisturbChanged: {
        if (doNotDisturb) {
            for (const notification of items) notification.dismiss()
            items = []
        }
    }

    NotificationServer {
        id: server
        bodySupported: true
        actionsSupported: true
        imageSupported: true
        inlineReplySupported: true
        onNotification: notification => root.addNotification(notification)
    }

    // Transient notification popups.
    PanelWindow {
        id: popupWindow
        screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null

        anchors {
            top: true
            right: true
        }
        margins {
            top: 8
            right: 8
        }

        implicitWidth: 360
        implicitHeight: Math.min(contentColumn.implicitHeight, 640)
        color: "transparent"
        exclusiveZone: 0
        visible: root.items.length > 0 && !root.doNotDisturb && !root.historyOpen

        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell-notifications"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

        Column {
            id: contentColumn
            anchors.right: parent.right
            width: parent.width
            spacing: 8

            Repeater {
                model: root.items

                Rectangle {
                    id: card
                    required property var modelData
                    property string replyText: ""
                    width: parent.width
                    implicitHeight: cardBody.implicitHeight + 24
                    radius: 10
                    color: Theme.bgPanel
                    border.width: 1
                    border.color: modelData.urgency === NotificationUrgency.Critical
                                  ? Theme.red : Theme.border

                    function sendReply() {
                        const text = card.replyText.trim()
                        if (text.length === 0) return
                        card.modelData.sendInlineReply(text)
                        card.replyText = ""
                    }

                    readonly property real timeout: {
                        if (modelData.expireTimeout > 0) return modelData.expireTimeout
                        if (modelData.urgency === NotificationUrgency.Critical) return 0
                        return 5000
                    }

                    Timer {
                        interval: card.timeout
                        running: card.timeout > 0 && card.visible
                        onTriggered: card.modelData.expire()
                    }

                    Column {
                        id: cardBody
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 12
                        spacing: 4

                        Item {
                            width: parent.width
                            height: 18

                            Row {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 8

                                Image {
                                    width: 18
                                    height: 18
                                    source: root.iconSource(card.modelData.appIcon)
                                    sourceSize.width: 18
                                    sourceSize.height: 18
                                    fillMode: Image.PreserveAspectFit
                                    visible: source !== ""
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Text {
                                    text: card.modelData.appName || "Notification"
                                    color: Theme.subtext
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }

                            Item {
                                width: 16
                                height: 16
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter

                                Rectangle {
                                    anchors.fill: parent
                                    radius: 4
                                    color: closeArea.containsMouse ? Theme.surfaceHover : "transparent"
                                    Text {
                                        anchors.centerIn: parent
                                        text: "✕"
                                        color: Theme.subtext
                                        font.pixelSize: 11
                                    }
                                }

                                MouseArea {
                                    id: closeArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: card.modelData.dismiss()
                                }
                            }
                        }

                        Text {
                            width: parent.width
                            text: card.modelData.summary || ""
                            color: Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            wrapMode: Text.Wrap
                            visible: text !== ""
                        }

                        Text {
                            width: parent.width
                            text: card.modelData.body || ""
                            color: Theme.subtext
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            wrapMode: Text.Wrap
                            visible: text !== ""
                        }

                        Rectangle {
                            visible: card.modelData.hasInlineReply === true
                            width: parent.width
                            height: 30
                            radius: 6
                            color: Theme.bg
                            border.width: 1
                            border.color: replyInput.activeFocus
                                          ? Theme.blue : Theme.surfaceAlt

                            TextInput {
                                id: replyInput
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 48
                                verticalAlignment: TextInput.AlignVCenter
                                color: Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                clip: true
                                text: card.replyText
                                onTextChanged: card.replyText = text
                                onAccepted: card.sendReply()
                                Keys.onEscapePressed: {
                                    card.replyText = ""
                                    replyInput.focus = false
                                }
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.leftMargin: 8
                                text: card.modelData.inlineReplyPlaceholder || "Reply…"
                                color: Theme.muted
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                visible: replyInput.text === ""
                            }

                            Rectangle {
                                anchors.right: parent.right
                                anchors.rightMargin: 4
                                anchors.verticalCenter: parent.verticalCenter
                                width: 40
                                height: 22
                                radius: 5
                                color: card.replyText.trim().length > 0
                                       ? (replySendArea.containsMouse
                                          ? Theme.cyan : Theme.blue)
                                       : Theme.surfaceAlt
                                opacity: card.replyText.trim().length > 0 ? 1 : 0.5

                                Text {
                                    anchors.centerIn: parent
                                    text: "Send"
                                    color: card.replyText.trim().length > 0
                                           ? Theme.bg : Theme.subtext
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                }

                                MouseArea {
                                    id: replySendArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    enabled: card.replyText.trim().length > 0
                                    onClicked: card.sendReply()
                                }
                            }
                        }

                        Row {
                            spacing: 6
                            visible: card.modelData.actions && card.modelData.actions.length > 0

                            Repeater {
                                model: card.modelData.actions || []

                                Rectangle {
                                    required property var modelData
                                    width: actionLabel.implicitWidth + 16
                                    height: 24
                                    radius: 6
                                    color: actionArea.containsMouse ? Theme.surfaceHover : Theme.surfaceAlt

                                    Text {
                                        id: actionLabel
                                        anchors.centerIn: parent
                                        text: modelData.text
                                        color: Theme.text
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                    }

                                    MouseArea {
                                        id: actionArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        onClicked: {
                                            modelData.invoke()
                                            card.modelData.dismiss()
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Notification history / DND panel.
    PanelWindow {
        id: historyWindow
        screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        color: "transparent"
        exclusiveZone: 0
        visible: root.historyOpen

        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell-notification-center"
        WlrLayershell.keyboardFocus: root.historyOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        onVisibleChanged: {
            if (visible) {
                historyRoot.forceActiveFocus()
            } else {
                root.showRules = false
                root.appRuleInput = ""
            }
        }

        Item {
            id: historyRoot
            anchors.fill: parent
            focus: true
            Keys.onEscapePressed: root.closeHistoryRequested()

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                hoverEnabled: false
                onClicked: root.closeHistoryRequested()
            }

            Rectangle {
                id: historyPanel
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.topMargin: 4
                anchors.rightMargin: 8
                width: 360
                height: Math.min(panelColumn.implicitHeight + 24, 640)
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
                    id: panelColumn
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 12
                    spacing: 10

                    Item {
                        width: parent.width
                        height: 24

                        Text {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Notifications"
                            color: Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                        }

                        Row {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 6

                            Rectangle {
                                width: 62
                                height: 24
                                radius: 6
                                color: root.doNotDisturb
                                       ? (dndArea.containsMouse ? Theme.yellow : Theme.yellow)
                                       : dndArea.containsMouse ? Theme.surfaceHover : Theme.surfaceAlt

                                Text {
                                    anchors.centerIn: parent
                                    text: root.doNotDisturb ? "DND on" : "DND off"
                                    color: root.doNotDisturb ? Theme.bg : Theme.text
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                }

                                MouseArea {
                                    id: dndArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: root.dndToggled()
                                }
                            }

                            Rectangle {
                                width: 46
                                height: 24
                                radius: 6
                                color: root.showRules ? Theme.blue
                                     : rulesHeaderArea.containsMouse
                                       ? Theme.surfaceHover : Theme.surfaceAlt

                                Text {
                                    anchors.centerIn: parent
                                    text: "Rules"
                                    color: root.showRules ? Theme.bg : Theme.text
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                }

                                MouseArea {
                                    id: rulesHeaderArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: root.showRules = !root.showRules
                                }
                            }

                            Rectangle {
                                visible: root.history.length > 0
                                width: 44
                                height: 24
                                radius: 6
                                color: clearArea.containsMouse ? Theme.surfaceHover : Theme.surfaceAlt

                                Text {
                                    anchors.centerIn: parent
                                    text: "Clear"
                                    color: Theme.text
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                }

                                MouseArea {
                                    id: clearArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: root.clearHistory()
                                }
                            }

                            Item {
                                width: 22
                                height: 22

                                Rectangle {
                                    anchors.fill: parent
                                    radius: 6
                                    color: closeArea2.containsMouse ? Theme.surfaceHover : "transparent"
                                    Text {
                                        anchors.centerIn: parent
                                        text: "✕"
                                        color: Theme.subtext
                                        font.pixelSize: 12
                                    }
                                }

                                MouseArea {
                                    id: closeArea2
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: root.closeHistoryRequested()
                                }
                            }
                        }
                    }

                    Rectangle {
                        visible: root.showRules
                        width: parent.width
                        height: rulesColumn.implicitHeight + 18
                        radius: 9
                        color: Theme.surface

                        Column {
                            id: rulesColumn
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 9
                            spacing: 5

                            Text {
                                text: "Per-app rules"
                                color: Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                            }

                            Text {
                                width: parent.width
                                text: "Mute hides popups but keeps history. Block drops notifications entirely."
                                color: Theme.muted
                                font.family: Theme.fontFamily
                                font.pixelSize: 9
                                wrapMode: Text.Wrap
                            }

                            Repeater {
                                model: root.appRuleList

                                Rectangle {
                                    id: ruleRow
                                    required property var modelData
                                    width: parent.width
                                    height: 28
                                    radius: 6
                                    color: Theme.bg

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 8
                                        anchors.rightMargin: 4
                                        spacing: 4

                                        Text {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: ruleRow.modelData.name
                                            color: Theme.text
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 10
                                            elide: Text.ElideRight
                                        }

                                        Rectangle {
                                            width: 48
                                            height: 20
                                            radius: 5
                                            color: ruleModeArea.containsMouse
                                                   ? Theme.surfaceHover
                                                   : Theme.surfaceAlt

                                            Text {
                                                anchors.centerIn: parent
                                                text: ruleRow.modelData.mode === "block"
                                                      ? "Block" : "Mute"
                                                color: ruleRow.modelData.mode === "block"
                                                       ? Theme.red : Theme.subtext
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 9
                                                font.weight: Font.DemiBold
                                            }

                                            MouseArea {
                                                id: ruleModeArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                onClicked: root.setAppRule(
                                                    ruleRow.modelData.name,
                                                    ruleRow.modelData.mode === "silent"
                                                    ? "block" : "silent")
                                            }
                                        }

                                        Item {
                                            width: 16
                                            height: 16

                                            Rectangle {
                                                anchors.fill: parent
                                                radius: 4
                                                color: ruleRemoveArea.containsMouse
                                                       ? Theme.surfaceHover : "transparent"
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: "✕"
                                                    color: Theme.subtext
                                                    font.pixelSize: 10
                                                }
                                            }

                                            MouseArea {
                                                id: ruleRemoveArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                onClicked: root.setAppRule(
                                                    ruleRow.modelData.name, "")
                                            }
                                        }
                                    }
                                }
                            }

                            Row {
                                width: parent.width
                                spacing: 4

                                Rectangle {
                                    width: parent.width - 42
                                    height: 26
                                    radius: 6
                                    color: Theme.bg
                                    border.width: 1
                                    border.color: ruleInput.activeFocus
                                                  ? Theme.blue : Theme.surfaceAlt

                                    TextInput {
                                        id: ruleInput
                                        anchors.fill: parent
                                        anchors.leftMargin: 7
                                        anchors.rightMargin: 7
                                        verticalAlignment: TextInput.AlignVCenter
                                        color: Theme.text
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        text: root.appRuleInput
                                        onTextChanged: root.appRuleInput = text
                                        onAccepted: root.addRuleFromInput()
                                    }

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.left: parent.left
                                        anchors.leftMargin: 7
                                        text: "Add app name…"
                                        color: Theme.muted
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        visible: ruleInput.text === ""
                                    }
                                }

                                Rectangle {
                                    width: 38
                                    height: 26
                                    radius: 6
                                    color: ruleAddArea.containsMouse
                                           ? Theme.cyan : Theme.blue
                                    opacity: root.appRuleInput.trim().length > 0 ? 1 : 0.5

                                    Text {
                                        anchors.centerIn: parent
                                        text: "Add"
                                        color: Theme.bg
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                    }

                                    MouseArea {
                                        id: ruleAddArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        enabled: root.appRuleInput.trim().length > 0
                                        onClicked: root.addRuleFromInput()
                                    }
                                }
                            }
                        }
                    }

                    Flickable {
                        id: historyFlick
                        width: parent.width
                        height: Math.min(historyList.implicitHeight, 520)
                        contentWidth: width
                        contentHeight: historyList.implicitHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        flickableDirection: Flickable.VerticalFlick
                        interactive: contentHeight > height

                        Column {
                            id: historyList
                            width: historyFlick.width - 6
                            spacing: 6

                            Text {
                                visible: root.history.length === 0
                                width: parent.width
                                text: "No notifications"
                                color: Theme.muted
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                            }

                            Repeater {
                                model: root.history

                                Rectangle {
                                    id: historyCard
                                    required property var modelData
                                    width: parent.width
                                    height: historyBody.implicitHeight + 18
                                    radius: 8
                                    color: Theme.surface

                                    Column {
                                        id: historyBody
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: 9
                                        spacing: 3

                                        RowLayout {
                                            width: parent.width
                                            height: 16
                                            spacing: 6

                                            Image {
                                                Layout.preferredWidth: 16
                                                Layout.preferredHeight: 16
                                                source: root.iconSource(historyCard.modelData.appIcon)
                                                sourceSize.width: 16
                                                sourceSize.height: 16
                                                fillMode: Image.PreserveAspectFit
                                                visible: source !== ""
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: historyCard.modelData.appName
                                                color: Theme.subtext
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 10
                                                elide: Text.ElideRight
                                            }

                                            Text {
                                                text: historyCard.modelData.time
                                                color: Theme.muted
                                                font.family: Theme.monoFamily
                                                font.pixelSize: 9
                                            }

                                            Text {
                                                text: root.appRules[historyCard.modelData.appName]
                                                      ? "Unmute" : "Mute"
                                                color: histMuteArea.containsMouse
                                                       ? Theme.cyan : Theme.muted
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 9

                                                MouseArea {
                                                    id: histMuteArea
                                                    anchors.fill: parent
                                                    anchors.leftMargin: -3
                                                    anchors.rightMargin: -3
                                                    hoverEnabled: true
                                                    onClicked: root.toggleAppMute(
                                                        historyCard.modelData.appName)
                                                }
                                            }

                                            Item {
                                                Layout.preferredWidth: 16
                                                Layout.preferredHeight: 16

                                                Rectangle {
                                                    anchors.fill: parent
                                                    radius: 4
                                                    color: histCloseArea.containsMouse ? Theme.surfaceHover : "transparent"
                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: "✕"
                                                        color: Theme.subtext
                                                        font.pixelSize: 10
                                                    }
                                                }

                                                MouseArea {
                                                    id: histCloseArea
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    onClicked: root.removeHistoryEntry(historyCard.modelData.id)
                                                }
                                            }
                                        }

                                        Text {
                                            width: parent.width
                                            text: historyCard.modelData.summary
                                            color: Theme.text
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                            wrapMode: Text.Wrap
                                            visible: text !== ""
                                        }

                                        Text {
                                            width: parent.width
                                            text: historyCard.modelData.body
                                            color: Theme.subtext
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 10
                                            wrapMode: Text.Wrap
                                            visible: text !== ""
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
