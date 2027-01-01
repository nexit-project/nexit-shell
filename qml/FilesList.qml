import QtQuick

Item {
    id: root

    required property FilesWindow files
    required property bool focused
    property bool kind: true        // that column

    component Head: Item {
        id: head
        required property FilesWindow files
        property string title
        property int sort
        property bool toRight: false
        readonly property bool chosen: files.sort === sort
        height: 25
        Row {
            x: head.toRight ? head.width - width - 8 : 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4
            KText { text: head.title; size: 11.5; weight: head.chosen ? Font.DemiBold : Font.Medium; color: Theme.ink(0x99) }
            Glyph {
                visible: head.chosen
                anchors.verticalCenter: parent.verticalCenter
                name: "chevron"
                size: 9
                rotation: head.files.ascending ? -90 : 90
                color: Theme.ink(0x99)
            }
        }
        MouseArea {
            anchors.fill: parent
            onClicked: head.files.sortBy(head.sort)
        }
    }
    component Cell: KText {
        property color tone
        anchors.verticalCenter: parent?.verticalCenter
        size: 12
        elide: Text.ElideRight
        color: tone
    }

    readonly property real _kind: width - 10 - (kind ? 150 : 0)
    readonly property real _size: _kind - 84
    readonly property real _date: _size - 170

    Head { files: root.files; x: 36; width: root._date - x; title: "Name"; sort: FilesWindow.Name }
    Head { files: root.files; x: root._date; width: 170; title: "Date Modified"; sort: FilesWindow.Modified }
    Head { files: root.files; x: root._size; width: 84; title: "Size"; sort: FilesWindow.Size; toRight: true }
    Head { visible: root.kind; files: root.files; x: root._kind; width: 150; title: "Kind"; sort: FilesWindow.Kind }
    Rectangle {
        y: 25
        width: parent.width
        height: 1
        color: Theme.ink(0x14)
    }
    ListView {
        id: view
        anchors.fill: parent
        anchors.topMargin: 26
        topMargin: 4
        bottomMargin: 4
        clip: true
        interactive: false
        model: root.files.entries
        delegate: FileCell {
            id: cell
            required property int index
            readonly property bool strong: selected && root.focused
            readonly property color dim: strong ? "#d9ffffff" : Theme.ink(0x8c)
            x: 10
            width: view.width - 20
            height: 26
            radius: 6
            files: root.files
            Rectangle {
                anchors.fill: parent
                radius: 6
                color: cell.strong ? Theme.accent : cell.selected ? Theme.ink(0x1f) : cell.index % 2 ? Theme.ink(0x08) : "transparent"
            }
            FileIcon { x: 6; y: 4; size: 18; thumbnail: false; entry: cell.entry }
            KText {
                visible: !cell.renaming
                x: 38
                width: root._date - 10 - x - 8
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideRight
                text: cell.entry.displayName
                size: 13
                color: cell.strong ? "#ffffff" : Theme.text
            }
            Loader {
                active: cell.renaming
                x: 33
                anchors.verticalCenter: parent.verticalCenter
                sourceComponent: RenameField { entry: cell.entry; owner: root.files; size: 13; centered: false; most: root._date - 51 }
            }
            Cell { x: root._date - 10 + 8; width: 154; text: cell.entry.dateText; tone: cell.dim }
            Cell { x: root._size - 10 + 8; width: 68; text: cell.entry.sizeText; tone: cell.dim; horizontalAlignment: Text.AlignRight }
            Cell { visible: root.kind; x: root._kind - 10 + 8; width: 134; text: cell.entry.kindText; tone: cell.dim }
        }
    }
    Scroller { view: view }
    Connections {
        target: root.files
        function onReveal(index) { view.positionViewAtIndex(index, ListView.Contain); }
    }
}
