import QtQuick

Rectangle {
    id: root

    property bool on: false
    signal toggled()

    implicitWidth: 38
    implicitHeight: 22
    radius: 11
    color: on ? "#34c759" : Theme.ink(0x29)
    Behavior on color { ColorAnimation { duration: Theme.fast } }
    Rectangle {
        x: root.on ? 18 : 2
        y: 2
        width: 18
        height: 18
        radius: 9
        color: "#ffffff"
        Behavior on x { NumberAnimation { duration: Theme.fast } }
        BoxShadow { z: -1; radius: 9; blurRadius: 2; offsetY: 1; color: "#33000000" }
    }
    MouseArea { anchors.fill: parent; onClicked: root.toggled() }
}
