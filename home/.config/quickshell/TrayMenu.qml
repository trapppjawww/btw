import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: root
    property bool open: false
    property var menuHandle: null
    property real anchorX: 0
    property var menuPath: []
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
    WlrLayershell.namespace: "quickshell-tray-menu"
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    onOpenChanged: {
        if (open) {
            menuPath = menuHandle ? [menuHandle] : []
            screenRoot.forceActiveFocus()
        } else {
            menuPath = []
        }
    }

    onMenuHandleChanged: {
        if (open) menuPath = menuHandle ? [menuHandle] : []
    }

    function rootPaneX() {
        return Math.max(8, Math.min(screenRoot.width - 188,
                                   Math.round(root.anchorX) - 172))
    }

    function paneX(index) {
        return Math.max(8, rootPaneX() - index * 182)
    }

    function openSubmenu(index, entry) {
        const next = root.menuPath.slice(0, index + 1)
        const alreadyOpen = root.menuPath.length === index + 2
            && root.menuPath[index + 1] === entry
        if (alreadyOpen) return
        next.push(entry)
        root.menuPath = next
    }

    function trimSubmenu(index) {
        if (root.menuPath.length > index + 1) {
            root.menuPath = root.menuPath.slice(0, index + 1)
        }
    }

    Item {
        id: screenRoot
        anchors.fill: parent
        focus: true

        Keys.onEscapePressed: {
            if (root.menuPath.length > 1)
                root.menuPath = root.menuPath.slice(0, root.menuPath.length - 1)
            else
                root.closeRequested()
        }

        // Clicking anywhere outside the menus closes them.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            hoverEnabled: false
            onClicked: root.closeRequested()
        }

        Repeater {
            model: root.menuPath

            Rectangle {
                id: pane
                required property var modelData
                required property int index
                width: 180
                height: menuColumn.implicitHeight + 12
                x: root.paneX(index)
                // The full-screen layer surface starts below the bar's exclusive
                // zone, so 4px here places the panel 4px below the bar.
                y: 4
                radius: 10
                color: Theme.bgPanel
                border.width: 1
                border.color: Theme.border

                QsMenuOpener {
                    id: opener
                    menu: pane.modelData
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.AllButtons
                    onWheel: wheel => wheel.accepted = true
                }

                Column {
                    id: menuColumn
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 6
                    spacing: 1

                    Repeater {
                        model: opener.children.values

                        Item {
                            id: entryDelegate
                            required property var modelData
                            width: menuColumn.width
                            height: modelData.isSeparator ? 9 : 30
                            opacity: modelData.enabled || modelData.isSeparator ? 1 : 0.4

                            Rectangle {
                                visible: entryDelegate.modelData.isSeparator
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 12
                                height: 1
                                color: Theme.surfaceAlt
                            }

                            Rectangle {
                                visible: !entryDelegate.modelData.isSeparator
                                anchors.fill: parent
                                radius: 6
                                color: entryDelegate.modelData.enabled && rowMouse.containsMouse
                                       ? Theme.surfaceHover : "transparent"

                                Row {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.leftMargin: 9
                                    anchors.rightMargin: 9
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 7

                                    Text {
                                        visible: entryDelegate.modelData.buttonType !== QsMenuButtonType.None
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 12
                                        text: entryDelegate.modelData.checkState === Qt.Checked ? "✓" : ""
                                        color: Theme.cyan
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                    }

                                    Image {
                                        visible: entryDelegate.modelData.icon !== ""
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 16
                                        height: 16
                                        source: entryDelegate.modelData.icon
                                        sourceSize.width: 16
                                        sourceSize.height: 16
                                        fillMode: Image.PreserveAspectFit
                                    }

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - 40
                                        text: entryDelegate.modelData.text
                                        color: rowMouse.containsMouse && entryDelegate.modelData.enabled
                                               ? Theme.cyan : Theme.text
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 13
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        visible: entryDelegate.modelData.hasChildren
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "›"
                                        color: Theme.subtext
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 15
                                    }
                                }

                                MouseArea {
                                    id: rowMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    enabled: entryDelegate.modelData.enabled
                                    onEntered: {
                                        if (entryDelegate.modelData.hasChildren)
                                            root.openSubmenu(pane.index, entryDelegate.modelData)
                                        else
                                            root.trimSubmenu(pane.index)
                                    }
                                    onClicked: {
                                        if (entryDelegate.modelData.hasChildren) {
                                            root.openSubmenu(pane.index, entryDelegate.modelData)
                                        } else {
                                            entryDelegate.modelData.triggered()
                                            root.closeRequested()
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
