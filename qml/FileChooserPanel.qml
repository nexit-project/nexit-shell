import QtQuick

// A program asks for files or for a place to save them.
GlassSurface {
    id: root

    required property ChooserSession session
    readonly property FilesWindow files: session.files
    readonly property string app: Sora.shell.app(session.appId).name ?? ""

    radius: 18
    elevation: 2
    tint: Theme.sidebar

    component Line: Rectangle { width: parent?.width ?? 0; height: 1; color: Theme.ink(0x14) }

    Component.onCompleted: {
        if (session.saving) {
            name.forceActiveFocus();
            name.select(0, session.stemLength);
        } else {
            Stage.desktop.forceActiveFocus();
        }
    }
    Component.onDestruction: if (name.activeFocus) Stage.desktop.forceActiveFocus()

    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
    FilesPlaces {
        y: 10
        width: 176
        height: parent.height - 20
        files: root.files
        sections: Files.chooserSidebar
    }
    Rectangle {
        anchors.fill: parent
        anchors.leftMargin: 176
        topRightRadius: root.radius
        bottomRightRadius: root.radius
        color: Qt.alpha(Theme.paper, 0xf7 / 255)

        // Who asks for what, and the name of the file to save.
        KText {
            id: title
            x: 16
            y: 14
            width: parent.width - 32
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: root.app ? root.session.title + " — " + root.app : root.session.title
            size: 13
            weight: Font.Bold
        }
        Row {
            id: saveAs
            visible: root.session.saving
            anchors.horizontalCenter: parent.horizontalCenter
            y: title.y + title.height + 10
            spacing: 8
            KText { anchors.verticalCenter: parent.verticalCenter; text: "Save As:"; size: 13 }
            Rectangle {
                width: 320
                height: 28
                radius: 7
                color: Theme.field
                border.width: name.activeFocus ? 2 : 1
                border.color: name.activeFocus ? "#800a84ff" : Theme.ink(0x22)
                TextInput {
                    id: name
                    anchors.fill: parent
                    anchors.leftMargin: 9
                    anchors.rightMargin: 9
                    clip: true
                    verticalAlignment: TextInput.AlignVCenter
                    font.pointSize: Theme.pt(13)
                    font.letterSpacing: -0.1
                    color: Theme.text
                    selectionColor: Qt.alpha(Theme.accent, 0.3)
                    selectedTextColor: Theme.text
                    selectByMouse: true
                    text: root.session.name
                    onTextEdited: root.session.name = text
                    Keys.onReturnPressed: root.session.accept()
                    Keys.onEnterPressed: root.session.accept()
                    Keys.onEscapePressed: root.session.cancel()
                    Keys.onTabPressed: Stage.desktop.forceActiveFocus()
                    Connections {
                        // A file was clicked: its name.
                        target: root.session
                        function onChanged() { if (name.text !== root.session.name) name.text = root.session.name; }
                    }
                }
            }
        }

        Item {
            id: tools
            y: (saveAs.visible ? saveAs.y + saveAs.height : title.y + title.height) + 2
            width: parent.width
            height: 46
            Row {
                id: ways
                x: 12
                anchors.verticalCenter: parent.verticalCenter
                ToolButton { glyph: "back"; usable: root.files.canGoBack; onTapped: root.files.goBack() }
                ToolButton { glyph: "forward"; usable: root.files.canGoForward; onTapped: root.files.goForward() }
            }
            PopupButton {
                // The way up, from here to the whole computer.
                x: ways.x + ways.width + 6
                anchors.verticalCenter: parent.verticalCenter
                most: Math.min(260, right.x - x - 6)
                icon: "folder"
                options: root.session.ways
                value: root.files.path
                onChosen: id => root.files.go(id)
            }
            Row {
                id: right
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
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
                            model: [["icons", FilesWindow.Icons], ["list", FilesWindow.List], ["columns", FilesWindow.Columns]]
                            ToolButton {
                                required property var modelData
                                glyph: modelData[0]
                                chosen: root.files.view === modelData[1]
                                onTapped: root.files.view = modelData[1]
                            }
                        }
                    }
                }
                FilesSearch { anchors.verticalCenter: parent.verticalCenter; files: root.files }
            }
            Line { anchors.bottom: parent.bottom }
        }

        Item {
            id: room
            anchors.top: tools.bottom
            anchors.bottom: below.top
            width: parent.width
            clip: true
            readonly property bool columns: root.files.view === FilesWindow.Columns && root.files.query === ""
            readonly property bool empty: root.files.entries.count === 0 && !columns

            MouseArea { anchors.fill: parent; onPressed: root.files.clearSelection() }
            KText {
                anchors.centerIn: parent
                visible: room.empty
                size: 13
                color: Theme.ink(0x66)
                text: root.files.query !== "" ? root.files.searching ? "Searching…" : "No Results"
                    : root.files.loading ? "Loading…" : root.session.wantsFolder ? "No folders here"
                    : root.session.filter >= 0 ? "Nothing here that can be chosen" : "This folder is empty"
            }
            Loader {
                anchors.fill: parent
                active: !room.empty
                sourceComponent: root.files.view === FilesWindow.Icons ? icons : room.columns ? columns : list
            }
        }

        Column {
            id: below
            anchors.bottom: parent.bottom
            width: parent.width

            Line { visible: questions.visible }
            Flow {
                // What else the program wants to know.
                id: questions
                visible: root.session.choices.length > 0
                x: 16
                width: parent.width - 32
                spacing: 18
                topPadding: 8
                bottomPadding: 8
                Repeater {
                    model: root.session.choices
                    Row {
                        id: question
                        required property var modelData
                        readonly property bool check: modelData.options.length === 0
                        height: 28
                        spacing: 6
                        Rectangle {
                            visible: question.check
                            anchors.verticalCenter: parent.verticalCenter
                            width: 14
                            height: 14
                            radius: 4
                            readonly property bool on: question.modelData.value === "true"
                            color: on ? Theme.accent : Theme.field
                            border.width: 1
                            border.color: Theme.ink(0x40)
                            KText { anchors.centerIn: parent; visible: parent.on; text: "✓"; size: 10; lineHeight: 10; color: "#ffffff" }
                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -6
                                onClicked: root.session.setChoice(question.modelData.id, parent.on ? "false" : "true")
                            }
                        }
                        KText { anchors.verticalCenter: parent.verticalCenter; text: question.modelData.label; size: 12 }
                        PopupButton {
                            visible: !question.check
                            options: question.modelData.options
                            value: question.modelData.value
                            onChosen: id => root.session.setChoice(question.modelData.id, id)
                        }
                    }
                }
            }
            Line {}
            Item {
                width: parent.width
                height: 50
                KlaraButton {
                    id: make
                    visible: root.session.makesFolders
                    x: 16
                    y: 10
                    text: "New Folder"
                    onTapped: root.session.newFolder()
                }
                PopupButton {
                    visible: root.session.filter >= 0
                    anchors.right: buttons.left
                    anchors.rightMargin: 12
                    y: 10
                    options: root.session.filters.map((f, i) => ({id: "" + i, label: f}))
                    value: "" + root.session.filter
                    onChosen: id => root.session.filter = +id
                }
                Row {
                    id: buttons
                    anchors.right: parent.right
                    anchors.rightMargin: 16
                    y: 10
                    spacing: 8
                    KlaraButton { text: "Cancel"; onTapped: root.session.cancel() }
                    KlaraButton { text: root.session.acceptLabel; primary: true; enabled: root.session.canAccept; onTapped: root.session.accept() }
                }
            }
        }
    }
    Component { id: icons; FilesIcons { files: root.files; focused: true } }
    Component { id: list; FilesList { files: root.files; focused: true; kind: false } }
    Component { id: columns; FilesColumns { files: root.files; focused: true } }
}
