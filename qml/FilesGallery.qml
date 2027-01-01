import QtQuick

// The selected file large, all of them in a strip below.
Item {
    id: root

    required property FilesWindow files
    required property bool focused
    readonly property var shown: files.shown ?? null

    Loader {
        anchors.fill: parent
        anchors.leftMargin: 24
        anchors.rightMargin: 24
        anchors.topMargin: 20
        anchors.bottomMargin: 88 + 8
        active: root.shown !== null
        sourceComponent: Item {
            readonly property bool renaming: root.files.renaming === root.shown.path
            FilePreview {
                anchors.fill: parent
                anchors.bottomMargin: 8 + about.height
                entry: root.shown
            }
            Column {
                id: about
                anchors.bottom: parent.bottom
                width: parent.width
                KText {
                    visible: !renaming
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: root.shown.displayName
                    size: 13
                    weight: Font.DemiBold
                }
                Loader {
                    active: renaming
                    visible: active
                    anchors.horizontalCenter: parent.horizontalCenter
                    sourceComponent: RenameField { entry: root.shown; owner: root.files; size: 13; weight: Font.DemiBold; most: about.width }
                }
                KText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: [root.shown.kindText, root.shown.isDir ? "" : root.shown.sizeText, root.shown.dateText].filter(t => t).join(" · ")
                    size: 11.5
                    color: Theme.muted
                }
            }
        }
    }
    ListView {
        id: strip
        width: parent.width
        height: 68
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 10
        orientation: ListView.Horizontal
        leftMargin: 16
        rightMargin: 16
        spacing: 8
        interactive: false
        model: root.files.entries
        delegate: FileCell {
            id: cell
            width: 68
            height: 68
            files: root.files
            Rectangle {
                anchors.fill: parent
                radius: 8
                color: "transparent"
                border.width: 2.5
                border.pixelAligned: false
                border.color: !cell.selected ? "transparent" : root.focused ? Theme.accent : "#66000000"
            }
            FileIcon { anchors.centerIn: parent; size: 55; entry: cell.entry }
        }
    }
    Scroller { id: scroller; view: strip; across: true }

    readonly property string _path: shown?.path ?? ""
    on_PathChanged: {
        const i = files.entries.indexOf(_path);
        if (i >= 0)
            scroller.glideTo(i * 76 + 16 - strip.width / 2 + 34);
    }
}
