import QtQuick

Window {
    width: 1440
    height: 900
    // The whole screen when it is the desktop of a system, else a window to try it.
    visibility: Qt.application.arguments.includes("--fullscreen") ? Window.FullScreen : Window.Windowed
    title: "Klara"
    color: "#000000"

    Desktop {
        anchors.fill: parent
        focus: true
    }
}
