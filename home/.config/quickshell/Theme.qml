pragma Singleton
import QtQuick

QtObject {
    property string mode: "dark"
    readonly property bool isLight: mode === "light"

    readonly property color bg: isLight ? "#eff1f5" : "#11111b"
    readonly property color bgTranslucent: isLight ? "#f2eff1f5" : "#f211111b"
    readonly property color bgPanel: isLight ? "#faeff1f5" : "#fa11111b"
    readonly property color surface: isLight ? "#e6e9ef" : "#1e1e2e"
    readonly property color surfaceAlt: isLight ? "#ccd0da" : "#313244"
    readonly property color surfaceHover: isLight ? "#bcc0cc" : "#45475a"
    readonly property color border: isLight ? "#661e66f5" : "#6689dcff"
    readonly property color text: isLight ? "#4c4f69" : "#cdd6f4"
    readonly property color subtext: isLight ? "#5c5f77" : "#a6adc8"
    readonly property color muted: isLight ? "#8c8fa1" : "#6c7086"
    readonly property color blue: isLight ? "#1e66f5" : "#89b4fa"
    readonly property color cyan: isLight ? "#209fb5" : "#89dcff"
    readonly property color green: isLight ? "#40a02b" : "#a6e3a1"
    readonly property color yellow: isLight ? "#df8e1d" : "#f9e2af"
    readonly property color red: isLight ? "#d20f39" : "#f38ba8"
    readonly property color mauve: isLight ? "#8839ef" : "#cba6f7"
    readonly property string fontFamily: "FiraCode Nerd Font"
    readonly property string monoFamily: "FiraCode Nerd Font Mono"
}
