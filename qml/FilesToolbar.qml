import QtQuick

Item {
    id: root

    required property TrackedWindow win
    required property FilesWindow files
    required property bool focused

    height: 52

    WindowDragArea {
        anchors.fill: parent
        win: root.win
    }
    Row {
        id: left
        x: 12
        anchors.verticalCenter: parent.verticalCenter
        WindowButtons {
            visible: !root.files.sidebar
            anchors.verticalCenter: parent.verticalCenter
            win: root.win
            focused: root.focused
        }
        Item { visible: !root.files.sidebar; width: 10; height: 1 }
        ToolButton { glyph: "back"; usable: root.files.canGoBack; onTapped: root.files.goBack() }
        ToolButton { glyph: "forward"; usable: root.files.canGoForward; onTapped: root.files.goForward() }
    }
    KText {
        anchors.left: left.right
        anchors.leftMargin: 8
        anchors.right: right.left
        anchors.verticalCenter: parent.verticalCenter
        elide: Text.ElideRight
        text: root.files.title
        size: 15
        weight: Font.Bold
        color: Theme.ink(root.focused ? 0xe0 : 0x66)
    }
    Row {
        id: right
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: views.width + 4
            height: 32
            radius: 9
            color: Theme.ink(0x0a)
            Row {
                id: views
                x: 2
                y: 2
                Repeater {
                    model: [["icons", FilesWindow.Icons], ["list", FilesWindow.List], ["columns", FilesWindow.Columns], ["gallery", FilesWindow.Gallery]]
                    ToolButton {
                        required property var modelData
                        glyph: modelData[0]
                        chosen: root.files.view === modelData[1]
                        onTapped: root.files.view = modelData[1]
                    }
                }
            }
        }
        Item { width: 6; height: 1 }
        ToolButton {
            id: more
            anchors.verticalCenter: parent.verticalCenter
            glyph: "more"
            onTapped: Stage.openFilesMenu(root.files, false, mapToItem(null, 0, height + 4))
        }
        Item { visible: empty.visible; width: 6; height: 1 }
        Rectangle {
            id: empty
            visible: root.files.path === Files.trash
            anchors.verticalCenter: parent.verticalCenter
            width: word.implicitWidth + 20
            height: 26
            radius: 7
            color: Theme.ink(0x12)
            KText {
                id: word
                anchors.centerIn: parent
                text: "Empty"
                size: 12.5
                weight: Font.Medium
                color: Theme.ink(Files.trashFull ? 0xd9 : 0x40)
            }
            MouseArea {
                anchors.fill: parent
                onClicked: Files.emptyTrash()
            }
        }
        Item { width: 8; height: 1 }

        FilesSearch {
            anchors.verticalCenter: parent.verticalCenter
            files: root.files
        }
    }
}
