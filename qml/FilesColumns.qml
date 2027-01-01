import QtQuick

// A column for each folder on the way, then a preview of the file.
Item {
    id: root

    required property FilesWindow files
    required property bool focused
    readonly property var shown: files.shown ?? null
    readonly property real _wide: files.columns.count * 230 + (shown ? 299 : 0)

    // The last column comes into view.
    on_WideChanged: {
        scroller.glideTo(_wide);
    }

    Flickable {
        id: view
        anchors.fill: parent
        interactive: false
        contentWidth: root._wide
        contentHeight: height

        Row {
            height: view.height
            Repeater {
                model: root.files.columns
                Item {
                    id: folder
                    required property FilesColumn column
                    required property int index
                    width: 230
                    height: view.height

                    FilesDrop { id: drop; anchors.fill: parent; dir: folder.column.path }
                    Rectangle { anchors.fill: parent; visible: drop.over; color: "#1a0a84ff" }
                    Rectangle { x: 229; width: 1; height: parent.height; color: Theme.ink(0x14) }
                    KText {
                        anchors.centerIn: parent
                        visible: folder.column.entries.count === 0
                        text: folder.column.loading ? "Loading…" : "Empty"
                        size: 12
                        color: Theme.ink(0x66)
                    }
                    ListView {
                        id: list
                        anchors.fill: parent
                        anchors.leftMargin: 6
                        anchors.rightMargin: 7
                        topMargin: 6
                        bottomMargin: 6
                        clip: true
                        interactive: false
                        model: folder.column.entries
                        delegate: FileCell {
                            id: cell
                            readonly property bool marked: selected || folder.column.open === entry.path
                            readonly property bool strong: marked && root.focused && folder.column.active
                            width: list.width
                            height: 24
                            radius: 5
                            files: root.files
                            column: folder.index
                            Rectangle {
                                anchors.fill: parent
                                radius: 5
                                color: cell.strong ? Theme.accent : cell.marked ? Theme.ink(0x1f) : "transparent"
                            }
                            FileIcon { x: 6; y: 4; size: 16; thumbnail: false; entry: cell.entry }
                            KText {
                                visible: !cell.renaming
                                x: 28
                                width: parent.width - x - 6 - (cell.entry.isDir ? 10 : 0)
                                anchors.verticalCenter: parent.verticalCenter
                                elide: Text.ElideRight
                                text: cell.entry.displayName
                                size: 12.5
                                color: cell.strong ? "#ffffff" : Theme.text
                            }
                            Loader {
                                active: cell.renaming
                                x: 23
                                anchors.verticalCenter: parent.verticalCenter
                                sourceComponent: RenameField { entry: cell.entry; owner: root.files; size: 12.5; centered: false; most: list.width - 28 }
                            }
                            Glyph {
                                visible: cell.entry.isDir
                                x: parent.width - 16
                                anchors.verticalCenter: parent.verticalCenter
                                name: "chevron"
                                size: 10
                                color: cell.strong ? "#ffffff" : Theme.ink(0x80)
                            }
                        }
                        Connections {
                            target: folder.column
                            function onReveal(index) { list.positionViewAtIndex(index, ListView.Contain); }
                        }
                    }
                    Scroller { view: list }
                }
            }
            Loader {
                active: root.shown !== null
                width: 299
                height: view.height
                sourceComponent: Item {
                    FilePreview {
                        anchors.fill: parent
                        anchors.margins: 16
                        anchors.bottomMargin: 26 + about.height
                        entry: root.shown
                        compact: true
                    }
                    Column {
                        id: about
                        x: 16
                        width: parent.width - 32
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 16
                        component Line: KText { width: parent?.width ?? 0; horizontalAlignment: Text.AlignHCenter; size: 11.5; color: Theme.muted }
                        Line { text: root.shown.displayName; size: 13; weight: Font.DemiBold; color: Theme.text; wrapMode: Text.Wrap }
                        Item { width: 1; height: 2 }
                        Line { text: root.shown.kindText + " · " + root.shown.sizeText }
                        Line { text: "Modified " + root.shown.dateText }
                    }
                }
            }
        }
    }
    Scroller { id: scroller; view: view; across: true }
}
