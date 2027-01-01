import QtQuick

// The same for every window, whatever its program is written with.
Item {
    id: root

    required property TrackedWindow win
    required property bool focused
    property real topRadius: 0

    implicitHeight: Theme.titleBarHeight

    Rectangle {
        anchors.fill: parent
        color: Theme.paper
        topLeftRadius: root.topRadius
        topRightRadius: root.topRadius
    }
    WindowDragArea {
        anchors.fill: parent
        win: root.win
    }
    WindowButtons {
        id: buttons
        x: 16
        anchors.verticalCenter: parent.verticalCenter
        win: root.win
        focused: root.focused
    }
    KText {
        anchors.left: buttons.right
        anchors.leftMargin: 18
        anchors.right: parent.right
        anchors.rightMargin: 16
        anchors.verticalCenter: parent.verticalCenter
        text: root.win.title
        size: 14
        weight: Font.DemiBold
        elide: Text.ElideRight
        color: Theme.dark ? Qt.rgba(1, 1, 1, root.focused ? 0.88 : 0.4) : Qt.rgba(0, 0, 0, root.focused ? 0.88 : 0.4)
    }
}
