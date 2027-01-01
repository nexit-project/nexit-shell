import QtQuick

// One file in a view: it can be clicked and dragged, and a folder takes files.
Item {
    id: root

    required property var entry
    required property bool selected
    required property FilesWindow files
    property int column: -1
    property real radius: 8
    property Item hit: root         // the part that can be clicked
    readonly property bool renaming: files.renaming === entry.path
    default property alias contents: inside.data

    Item {
        id: inside
        anchors.fill: parent
        opacity: Stage.carrier?.active && Stage.carrier.from === root.entry.path ? 0.45 : 1
    }
    FileArea {
        anchors.fill: root.hit === root ? parent : undefined
        x: root.hit.x
        y: root.hit.y
        width: root.hit.width
        height: root.hit.height
        entry: root.entry
        win: root.files
        column: root.column
        selected: root.selected
        renaming: root.renaming
    }
    FilesDrop {
        id: drop
        anchors.fill: parent
        enabled: root.entry.isDir
        dir: root.entry.path
    }
    Rectangle {
        anchors.fill: parent
        visible: drop.over
        radius: root.radius
        color: "#330a84ff"
        border.width: 2
        border.color: Theme.accent
    }
}
