import QtQuick

// A panel inside a window.
Rectangle {
    id: root

    property string title
    default property alias contents: rows.data

    width: 420
    height: rows.height + 40
    radius: 14
    color: Theme.sheet
    border.width: 1
    border.color: Theme.ink(0x1a)
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
    Column {
        id: rows
        x: 20
        y: 20
        width: parent.width - 40
        spacing: 14
        KText {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: root.title
            size: 14
            weight: Font.Bold
        }
    }
}
