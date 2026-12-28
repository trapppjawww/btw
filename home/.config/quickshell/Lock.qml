import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Pam

WlSessionLock {
    id: lock
    property bool lockRequested: false
    property string userName: Quickshell.env("USER") || "tj"
    signal unlockRequested()

    onLockRequestedChanged: {
        if (lockRequested) {
            lock.locked = true
        } else if (lock.locked) {
            lock.locked = false
        }
    }

    surface: Component {
        WlSessionLockSurface {
            id: surface
            color: "#000000"

            property string password: ""
            property string errorText: ""
            property bool authenticating: false

            Rectangle {
                anchors.fill: parent
                color: "#000000"

                Image {
                    anchors.fill: parent
                    source: "file://" + Quickshell.env("HOME") + "/.config/btw/wallpaper.png"
                    fillMode: Image.PreserveAspectCrop
                    opacity: 0.35
                    asynchronous: true
                }

                Rectangle {
                    anchors.fill: parent
                    color: "#99000000"
                }

                Column {
                    anchors.centerIn: parent
                    spacing: 18
                    width: 340

                    SystemClock {
                        id: lockClock
                        precision: SystemClock.Minutes
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Qt.formatDateTime(lockClock.date, "HH:mm")
                        color: Theme.text
                        font.family: Theme.monoFamily
                        font.pixelSize: 72
                        font.weight: Font.Light
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Qt.formatDateTime(lockClock.date, "dddd, MMMM d")
                        color: Theme.subtext
                        font.family: Theme.fontFamily
                        font.pixelSize: 15
                    }

                    Item { width: 1; height: 10 }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "  " + lock.userName
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: 16
                    }

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width
                        height: 46
                        radius: 10
                        color: Theme.bgPanel
                        border.width: 1
                        border.color: passwordInput.activeFocus ? Theme.blue : Theme.surfaceAlt

                        TextInput {
                            id: passwordInput
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            verticalAlignment: TextInput.AlignVCenter
                            echoMode: TextInput.Password
                            passwordCharacter: "•"
                            color: Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 16
                            focus: true
                            clip: true
                            text: surface.password
                            onTextChanged: surface.password = text
                            onAccepted: surface.submit()
                            Keys.onEscapePressed: {
                                surface.password = ""
                                passwordInput.text = ""
                            }
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.leftMargin: 14
                            text: "Password"
                            color: Theme.muted
                            font.family: Theme.fontFamily
                            font.pixelSize: 15
                            visible: passwordInput.text === ""
                        }
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: surface.errorText
                        color: Theme.red
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        visible: text !== ""
                    }

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 120
                        height: 36
                        radius: 9
                        color: unlockArea.pressed ? Theme.blue : Theme.surfaceAlt

                        Text {
                            anchors.centerIn: parent
                            text: surface.authenticating ? "Checking…" : "Unlock"
                            color: Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                        }

                        MouseArea {
                            id: unlockArea
                            anchors.fill: parent
                            onClicked: surface.submit()
                        }
                    }
                }
            }

            function submit() {
                if (surface.authenticating || surface.password.length === 0) return
                surface.errorText = ""
                surface.authenticating = true
                if (!pam.start()) {
                    surface.authenticating = false
                    surface.errorText = "Could not start authentication"
                }
            }

            PamContext {
                id: pam
                user: lock.userName
                config: "login"

                onResponseRequiredChanged: {
                    if (surface.authenticating && pam.responseRequired && pam.active) {
                        pam.respond(surface.password)
                    }
                }

                onCompleted: result => {
                    surface.authenticating = false
                    if (result === PamResult.Success) {
                        surface.password = ""
                        passwordInput.text = ""
                        lock.unlockRequested()
                    } else {
                        surface.errorText = "Incorrect password"
                        surface.password = ""
                        passwordInput.text = ""
                        passwordInput.forceActiveFocus()
                    }
                }

                onError: error => {
                    surface.authenticating = false
                    surface.errorText = "Authentication error"
                }
            }

            Component.onCompleted: passwordInput.forceActiveFocus()
        }
    }
}
