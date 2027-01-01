import QtQuick

// The plain wallpaper, a little darker where there is text on it.
Item {
    Image {
        anchors.fill: parent
        source: parent.width > 0 ? Sora.wallpaper(Sora.picture, "main", parent.width, parent.height, Screen.devicePixelRatio) : ""
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: "#40000000" }
            GradientStop { position: 0.35; color: "#00000000" }
            GradientStop { position: 0.6; color: "#00000000" }
            GradientStop { position: 1; color: "#66000000" }
        }
    }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onWheel: wheel => wheel.accepted = true }
}
