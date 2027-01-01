import QtQuick

Item {
    id: root

    required property TrackedWindow win
    required property FilesWindow files
    required property bool focused

    height: 52

    component ToolButton: Rectangle {
        id: tool
        property string glyph
        property bool usable: true
        property bool chosen: false
        signal tapped()

        width: 30
        height: 28
        radius: 7
        color: chosen ? Theme.ink(0x1f) : mouse.containsMouse && usable ? Theme.ink(0x0f) : "transparent"
        Glyph {
            anchors.centerIn: parent
            name: tool.glyph
            size: 15
            color: Theme.ink(tool.usable ? 0xb3 : 0x33)
        }
        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            onClicked: if (tool.usable) tool.tapped()
        }
    }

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

        Rectangle {
            id: search
            anchors.verticalCenter: parent.verticalCenter
            width: input.activeFocus || input.text !== "" ? 200 : 140
            height: 28
            radius: 8
            color: Theme.ink(0x0f)
            border.width: 2
            border.color: input.activeFocus ? "#800a84ff" : "transparent"
            Behavior on width { NumberAnimation { duration: Theme.fast } }

            function clear() {
                input.text = "";
                root.files.search("");
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.IBeamCursor
                onPressed: input.forceActiveFocus()
            }
            Glyph { x: 10; anchors.verticalCenter: parent.verticalCenter; name: "search"; size: 13; color: Theme.ink(0x80) }
            KText {
                x: 29
                anchors.verticalCenter: parent.verticalCenter
                visible: input.text === ""
                text: "Search"
                size: 12.5
                color: Theme.ink(0x66)
            }
            TextInput {
                id: input
                anchors.fill: parent
                anchors.leftMargin: 29
                anchors.rightMargin: text ? 24 : 10
                clip: true
                verticalAlignment: TextInput.AlignVCenter
                font.pointSize: Theme.pt(12.5)
                font.letterSpacing: -0.1
                color: Theme.text
                selectionColor: Qt.alpha(Theme.accent, 0.3)
                selectedTextColor: Theme.text
                selectByMouse: true
                onTextEdited: root.files.search(text)
                Keys.onEscapePressed: {
                    search.clear();
                    Stage.desktop.forceActiveFocus();
                }
            }
            Glyph {
                visible: input.text !== ""
                anchors.right: parent.right
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                name: "close"
                size: 12
                color: Theme.ink(0x80)
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -5
                    onClicked: search.clear()
                }
            }
            Connections {
                target: Files
                function onFindRequested(window) {
                    if (window !== root.files)
                        return;
                    input.forceActiveFocus();
                    input.selectAll();
                }
            }
            Connections {
                // The search ended because the window went to another folder.
                target: root.files
                function onPathChanged() { input.text = ""; }
                function onChanged() {
                    if (root.files.query === "" && !input.activeFocus)
                        input.text = "";
                }
            }
        }
    }
}
