import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: root
    required property var modelData
    screen: modelData

    property string source: ""
    property string fitMode: "crop"
    property int fadeDuration: 700
    property bool frontIsA: true

    readonly property int imageFillMode:
        fitMode === "fit" ? Image.PreserveAspectFit
        : fitMode === "stretch" ? Image.Stretch
        : fitMode === "tile" ? Image.Tile
        : Image.PreserveAspectCrop

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    color: Theme.bg
    exclusiveZone: 0

    WlrLayershell.layer: WlrLayer.Background
    WlrLayershell.namespace: "quickshell-wallpaper"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    function toUrl(path) {
        if (!path) return ""
        if (path.startsWith("file://") || path.startsWith(":")) return path
        return "file://" + path
    }

    function showWallpaper(path) {
        const url = root.toUrl(path)
        if (url === "") return

        if (root.frontIsA) {
            if (imageA.source === url) return
            if (String(imageA.source) === "") {
                imageA.source = url
                imageA.opacity = 1
                imageB.opacity = 0
                return
            }
            imageB.source = url
            imageB.opacity = 1
            imageA.opacity = 0
            root.frontIsA = false
        } else {
            if (imageB.source === url) return
            imageA.source = url
            imageA.opacity = 1
            imageB.opacity = 0
            root.frontIsA = true
        }
    }

    onSourceChanged: showWallpaper(source)
    Component.onCompleted: {
        if (source !== "") showWallpaper(source)
    }

    Image {
        id: imageA
        anchors.fill: parent
        fillMode: root.imageFillMode
        asynchronous: true
        opacity: 0

        Behavior on opacity {
            NumberAnimation { duration: root.fadeDuration; easing.type: Easing.InOutQuad }
        }
    }

    Image {
        id: imageB
        anchors.fill: parent
        fillMode: root.imageFillMode
        asynchronous: true
        opacity: 0

        Behavior on opacity {
            NumberAnimation { duration: root.fadeDuration; easing.type: Easing.InOutQuad }
        }
    }
}
