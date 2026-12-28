import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Polkit

PanelWindow {
    id: root

    readonly property var flow: agent.flow
    readonly property bool active: agent.isActive

    screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    color: "transparent"
    exclusiveZone: 0
    visible: active

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-polkit"
    WlrLayershell.keyboardFocus: active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    PolkitAgent {
        id: agent

        onIsActiveChanged: {
            if (agent.isActive) {
                pwInput.text = ""
                focusTimer.restart()
            }
        }
    }

    Timer {
        id: focusTimer
        interval: 60
        repeat: false
        onTriggered: {
            pwInput.text = ""
            pwInput.forceActiveFocus()
        }
    }

    Connections {
        target: root.flow
        function onIsResponseRequiredChanged() {
            if (root.flow && root.flow.isResponseRequired) {
                pwInput.text = ""
                pwInput.forceActiveFocus()
            }
        }
    }

    function submit() {
        if (!root.flow || !root.flow.isResponseRequired) return
        if (pwInput.text.length === 0 && !root.flow.responseVisible) return
        const value = pwInput.text
        pwInput.text = ""
        root.flow.submit(value)
        pwInput.forceActiveFocus()
    }

    function cancel() {
        if (root.flow) root.flow.cancelAuthenticationRequest()
        pwInput.text = ""
    }

    Rectangle {
        anchors.fill: parent
        color: "#aa000000"

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onWheel: wheel => wheel.accepted = true
        }
    }

    Rectangle {
        id: card
        anchors.centerIn: parent
        width: Math.min(480, parent.width - 48)
        height: contentColumn.implicitHeight + 36
        radius: 14
        color: Theme.bgPanel
        border.width: 1
        border.color: Theme.border

        Column {
            id: contentColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 18
            spacing: 12

            Row {
                width: parent.width
                spacing: 10

                Rectangle {
                    width: 34
                    height: 34
                    radius: 8
                    color: Theme.surface

                    Image {
                        id: actionIcon
                        anchors.fill: parent
                        anchors.margins: 6
                        source: {
                            const icon = root.flow ? root.flow.iconName : ""
                            if (!icon) return ""
                            return Quickshell.iconPath(icon, true)
                        }
                        sourceSize.width: 22
                        sourceSize.height: 22
                        fillMode: Image.PreserveAspectFit
                        visible: status === Image.Ready
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: !actionIcon.visible
                        text: ""
                        color: Theme.yellow
                        font.family: Theme.fontFamily
                        font.pixelSize: 16
                    }
                }

                Column {
                    width: parent.width - 44
                    spacing: 2

                    Text {
                        width: parent.width
                        text: "Authentication Required"
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                    }

                    Text {
                        width: parent.width
                        text: root.flow ? root.flow.message : ""
                        color: Theme.subtext
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        wrapMode: Text.Wrap
                    }
                }
            }

            Text {
                width: parent.width
                visible: root.flow && root.flow.supplementaryMessage !== ""
                text: root.flow ? root.flow.supplementaryMessage : ""
                color: root.flow && root.flow.supplementaryIsError ? Theme.red : Theme.subtext
                font.family: Theme.fontFamily
                font.pixelSize: 11
                wrapMode: Text.Wrap
            }

            // Identity selection when more than one identity is allowed.
            Flow {
                width: parent.width
                spacing: 6
                visible: root.flow && root.flow.identities && root.flow.identities.length > 1

                Repeater {
                    model: root.flow && root.flow.identities ? root.flow.identities : []

                    Rectangle {
                        required property var modelData
                        readonly property bool selected: root.flow
                            && root.flow.selectedIdentity
                            && root.flow.selectedIdentity.id === modelData.id
                        width: identLabel.implicitWidth + 20
                        height: 26
                        radius: 6
                        color: selected ? Theme.blue : identArea.containsMouse ? Theme.surfaceHover : Theme.surface

                        Text {
                            id: identLabel
                            anchors.centerIn: parent
                            text: modelData.displayName || modelData.string
                            color: parent.selected ? Theme.bg : Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                        }

                        MouseArea {
                            id: identArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: {
                                if (root.flow) root.flow.selectedIdentity = modelData
                            }
                        }
                    }
                }
            }

            Text {
                width: parent.width
                visible: root.flow && root.flow.identities && root.flow.identities.length === 1
                text: {
                    if (!root.flow || !root.flow.selectedIdentity) return ""
                    const id = root.flow.selectedIdentity
                    return "Signing in as " + (id.displayName || id.string)
                }
                color: Theme.subtext
                font.family: Theme.fontFamily
                font.pixelSize: 11
            }

            Item {
                width: parent.width
                height: promptRow.implicitHeight

                Text {
                    id: promptRow
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.flow && root.flow.inputPrompt !== ""
                          ? root.flow.inputPrompt : "Password"
                    color: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                }
            }

            Rectangle {
                width: parent.width
                height: 42
                radius: 8
                color: Theme.bg
                border.width: 1
                border.color: pwInput.activeFocus ? Theme.blue : Theme.surfaceAlt
                opacity: root.flow && root.flow.isResponseRequired ? 1 : 0.6

                TextInput {
                    id: pwInput
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    verticalAlignment: TextInput.AlignVCenter
                    color: Theme.text
                    selectionColor: Theme.blue
                    selectedTextColor: Theme.bg
                    font.family: Theme.fontFamily
                    font.pixelSize: 14
                    echoMode: root.flow && root.flow.responseVisible
                              ? TextInput.Normal : TextInput.Password
                    passwordCharacter: "•"
                    enabled: root.flow && root.flow.isResponseRequired
                    focus: true
                    clip: true
                    onAccepted: root.submit()
                    Keys.onEscapePressed: root.cancel()
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.leftMargin: 12
                    visible: pwInput.text === "" && root.flow && root.flow.isResponseRequired
                    text: root.flow && root.flow.responseVisible ? "Enter response" : "Password"
                    color: Theme.muted
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                }
            }

            Text {
                width: parent.width
                visible: root.flow && root.flow.failed
                text: "Authentication failed. Please try again."
                color: Theme.red
                font.family: Theme.fontFamily
                font.pixelSize: 11
            }

            Item {
                width: parent.width
                height: 34

                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    Rectangle {
                        width: 76
                        height: 32
                        radius: 7
                        color: cancelArea.containsMouse ? Theme.surfaceHover : Theme.surfaceAlt

                        Text {
                            anchors.centerIn: parent
                            text: "Cancel"
                            color: Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                        }

                        MouseArea {
                            id: cancelArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: root.cancel()
                        }
                    }

                    Rectangle {
                        width: 96
                        height: 32
                        radius: 7
                        opacity: root.flow && root.flow.isResponseRequired ? 1 : 0.45
                        color: submitArea.containsMouse ? Theme.blue : Theme.surfaceAlt

                        Text {
                            anchors.centerIn: parent
                            text: "Authenticate"
                            color: submitArea.containsMouse ? Theme.bg : Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }

                        MouseArea {
                            id: submitArea
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: root.flow && root.flow.isResponseRequired
                            onClicked: root.submit()
                        }
                    }
                }
            }
        }
    }
}
