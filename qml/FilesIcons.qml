import QtQuick

Item {
    id: root

    required property FilesWindow files
    required property bool focused
    readonly property int perRow: Math.max(1, Math.floor((width - 24) / 100))
    onPerRowChanged: files.perRow = perRow
    Component.onCompleted: files.perRow = perRow

    GridView {
        id: view
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        topMargin: 12
        bottomMargin: 12
        interactive: false
        cellWidth: Math.floor(width / root.perRow * 64) / 64
        cellHeight: 104
        model: root.files.entries
        delegate: FileCell {
            id: cell
            width: view.cellWidth
            height: view.cellHeight
            files: root.files
            hit: tile
            IconTile {
                id: tile
                // A little wider than the name.
                x: (cell.width - width) / 2
                width: Math.min(cell.width, 94)
                height: implicitHeight
                entry: cell.entry
                selected: cell.selected
                focused: root.focused
                renaming: cell.renaming
                owner: root.files
            }
        }
    }
    Scroller { view: view; anchors.rightMargin: -12 }
    Connections {
        target: root.files
        function onReveal(index) { view.positionViewAtIndex(index, GridView.Contain); }
    }
}
