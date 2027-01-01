import QtQuick

Rectangle {
    id: root

    property string text
    property bool primary: false
    signal tapped()

    readonly property color fill: primary ? Theme.accent : Theme.ink(0x14)
    implicitWidth: Math.max(72, label.implicitWidth + 28)
    implicitHeight: 28
    radius: 7
    opacity: enabled ? 1 : 0.4
    color: mouse.pressed ? Qt.tint(fill, "#26000000") : fill
    KText {
        id: label
        anchors.centerIn: parent
        text: root.text
        size: 13
        weight: Font.Medium
        color: root.primary ? "#ffffff" : Theme.text
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        onClicked: root.tapped()
    }
}
