import QtQuick

// An icon with its name below, in the Icons view and on the desktop.
Item {
    id: root

    required property var entry
    property bool selected: false
    property bool focused: false
    property bool onWallpaper: false
    property real iconSize: 56
    property bool renaming: false
    property var owner: null        // who is renaming: a window or the desktop

    implicitHeight: box.height + 3 + (renaming ? 20 : label.height)

    Rectangle {
        id: box
        anchors.horizontalCenter: parent.horizontalCenter
        width: root.iconSize + 8
        height: root.iconSize + 8
        radius: 8
        color: root.selected ? Theme.ink(0x2e) : "transparent"
        FileIcon {
            x: 4
            y: 4
            size: root.iconSize
            entry: root.entry
        }
        Rectangle {
            visible: root.entry.isLink
            x: 4
            y: parent.height - height - 4
            width: 14
            height: 14
            radius: 3
            color: "#ffffff"
            BoxShadow { z: -1; radius: 3; blurRadius: 1; color: "#40000000" }
            KText { anchors.centerIn: parent; text: "↗"; size: 10; lineHeight: 10; color: "#000000" }
        }
    }
    Rectangle {
        id: label
        visible: !root.renaming
        anchors.horizontalCenter: parent.horizontalCenter
        y: box.height + 3
        width: text.width + 10
        height: text.height + 2
        radius: 5
        color: !root.selected ? "transparent" : root.focused ? Theme.accent : "#66000000"
        KText {
            id: text
            x: 5
            y: 1
            width: Math.min(84, Math.ceil(wanted.implicitWidth))
            text: root.entry.displayName
            size: 12
            weight: root.onWallpaper ? Font.Medium : Font.Normal
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
            shadow: root.onWallpaper && !root.selected
            color: root.selected || root.onWallpaper ? "#ffffff" : Theme.text
        }
        KText {
            id: wanted // how wide it would be on one line
            visible: false
            text: text.text
            size: text.size
            weight: text.weight
        }
    }
    Loader {
        active: root.renaming
        anchors.horizontalCenter: parent.horizontalCenter
        y: box.height + 3
        sourceComponent: RenameField {
            entry: root.entry
            owner: root.owner
            most: 180
        }
    }
}
