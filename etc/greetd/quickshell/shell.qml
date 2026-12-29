import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Greetd

ShellRoot {
    id: root

    property var userList: []
    property int userIndex: 0
    property string loginUser: ""
    property int resetToken: 0
    property bool launching: false
    readonly property string currentUser: loginUser.length > 0
        ? loginUser
        : (userList.length > 0 ? userList[userIndex] : "")

    function loadUsers(text) {
        const list = String(text).trim()
            .split(/\r?\n/)
            .map(line => line.trim())
            .filter(line => line.length > 0)
        root.userList = list
        if (list.length > 0) {
            if (root.userIndex < 0 || root.userIndex >= list.length)
                root.userIndex = 0
            root.loginUser = list[root.userIndex]
        } else {
            root.loginUser = "trapppjawww"
        }
    }

    function cycleUser(step) {
        if (root.launching || root.userList.length < 2) return
        root.userIndex = (root.userIndex + step + root.userList.length) % root.userList.length
        root.loginUser = root.userList[root.userIndex]
        root.resetToken += 1
    }

    Process {
        id: userScan
        command: [
            "sh", "-c",
            "getent passwd | awk -F: '$3 >= 1000 && $3 < 65534 && $7 !~ /(nologin|false)$/ { print $1 }'"
        ]
        running: true
        stdout: StdioCollector {
            id: userScanOut
            waitForEnd: true
            onStreamFinished: root.loadUsers(userScanOut.text)
        }
    }

    WlSessionLock {
        id: lock
        locked: false

        Component.onCompleted: Qt.callLater(() => { lock.locked = true })

        surface: Component {
            WlSessionLockSurface {
                id: surface
                color: "#000000"

                property string password: ""
                property string errorText: ""
                property bool authenticating: false

                Connections {
                    target: root
                    function onResetTokenChanged() {
                        surface.password = ""
                        surface.errorText = ""
                        surface.authenticating = false
                        passwordInput.text = ""
                        passwordInput.forceActiveFocus()
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    color: "#000000"

                    Image {
                        anchors.fill: parent
                        source: Qt.resolvedUrl("wallpaper.png")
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
                            id: greeterClock
                            precision: SystemClock.Minutes
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: Qt.formatDateTime(greeterClock.date, "HH:mm")
                            color: Theme.text
                            font.family: Theme.monoFamily
                            font.pixelSize: 72
                            font.weight: Font.Light
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: Qt.formatDateTime(greeterClock.date, "dddd, MMMM d")
                            color: Theme.subtext
                            font.family: Theme.fontFamily
                            font.pixelSize: 15
                        }

                        Item { width: 1; height: 10 }

                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: 12

                            Rectangle {
                                visible: root.userList.length > 1
                                width: 28
                                height: 28
                                radius: 8
                                anchors.verticalCenter: parent.verticalCenter
                                color: prevUserArea.pressed ? Theme.blue : Theme.surfaceAlt

                                Text {
                                    anchors.centerIn: parent
                                    text: "‹"
                                    color: Theme.text
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 18
                                }

                                MouseArea {
                                    id: prevUserArea
                                    anchors.fill: parent
                                    onClicked: root.cycleUser(-1)
                                }
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "  " + (root.currentUser.length > 0 ? root.currentUser : "user")
                                color: Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 16
                            }

                            Rectangle {
                                visible: root.userList.length > 1
                                width: 28
                                height: 28
                                radius: 8
                                anchors.verticalCenter: parent.verticalCenter
                                color: nextUserArea.pressed ? Theme.blue : Theme.surfaceAlt

                                Text {
                                    anchors.centerIn: parent
                                    text: "›"
                                    color: Theme.text
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 18
                                }

                                MouseArea {
                                    id: nextUserArea
                                    anchors.fill: parent
                                    onClicked: root.cycleUser(1)
                                }
                            }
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
                                enabled: !surface.authenticating && !root.launching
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
                            horizontalAlignment: Text.AlignHCenter
                            width: parent.width
                            wrapMode: Text.WordWrap
                        }

                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 120
                            height: 36
                            radius: 9
                            color: unlockArea.pressed ? Theme.blue : Theme.surfaceAlt
                            opacity: (surface.authenticating || root.launching) ? 0.7 : 1

                            Text {
                                anchors.centerIn: parent
                                text: root.launching ? "Starting…"
                                    : surface.authenticating ? "Checking…" : "Sign in"
                                color: Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                            }

                            MouseArea {
                                id: unlockArea
                                anchors.fill: parent
                                enabled: !surface.authenticating && !root.launching
                                onClicked: surface.submit()
                            }
                        }
                    }
                }

                function submit() {
                    if (root.launching || surface.authenticating || surface.password.length === 0)
                        return
                    if (root.currentUser.length === 0) {
                        surface.errorText = "No login user found"
                        return
                    }
                    if (!Greetd.available) {
                        surface.errorText = "greetd is not running"
                        return
                    }
                    surface.errorText = ""
                    surface.authenticating = true
                    Greetd.createSession(root.currentUser)
                }

                Connections {
                    target: Greetd

                    function onAuthMessage(message, error, responseRequired, echoResponse) {
                        if (responseRequired)
                            Greetd.respond(surface.password)
                    }

                    function onAuthFailure(message) {
                        surface.authenticating = false
                        surface.errorText = "Incorrect password"
                        surface.password = ""
                        passwordInput.text = ""
                        passwordInput.forceActiveFocus()
                    }

                    function onError(error) {
                        surface.authenticating = false
                        surface.errorText = "Authentication error"
                        surface.password = ""
                        passwordInput.text = ""
                        Greetd.cancelSession()
                        passwordInput.forceActiveFocus()
                    }

                    function onReadyToLaunch() {
                        if (root.launching) return
                        surface.authenticating = false
                        root.launching = true
                        Greetd.launch(
                            ["/usr/bin/niri-session"],
                            [
                                "XDG_SESSION_TYPE=wayland",
                                "XDG_SESSION_DESKTOP=niri",
                                "XDG_CURRENT_DESKTOP=niri"
                            ],
                            true
                        )
                    }
                }

                Component.onCompleted: passwordInput.forceActiveFocus()
            }
        }
    }
}
