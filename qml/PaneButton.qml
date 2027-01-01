import QtQuick

// A title on the Pane: a pill of glass while its menu is open.
Item {
    id: root

    property bool active: false
    property bool lightHighlight: true
    property real sidePadding: 9
    property real contentWidth: 0
    signal pressed()
    signal pointed()

    width: contentWidth + sidePadding * 2
    height: Theme.paneHeight

    Rectangle {
        anchors.fill: parent
        anchors.topMargin: 3
        anchors.bottomMargin: 3
        radius: Theme.menuItemRadius
        color: root.lightHighlight ? Qt.rgba(1, 1, 1, root.active ? 0.26 : 0) : Qt.rgba(0, 0, 0, root.active ? 0.12 : 0)
        Behavior on color { ColorAnimation { duration: Theme.fast } }
    }
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        onPressed: root.pressed()
        onEntered: root.pointed()
    }
}
