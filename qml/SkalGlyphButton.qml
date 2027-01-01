import QtQuick

Rectangle {
    id: root

    property alias name: glyph.name
    property real size: 22
    property color ink
    signal tapped()

    width: size
    height: size
    radius: 5
    color: Qt.alpha(ink, mouse.pressed ? 0.2 : mouse.containsMouse ? 0.14 : 0)
    Glyph {
        id: glyph
        anchors.centerIn: parent
        size: root.size * 0.68
        color: Qt.alpha(root.ink, 0.75)
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        onClicked: root.tapped()
    }
}
