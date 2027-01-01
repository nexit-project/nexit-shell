import QtQuick

// Looks for files in the folder of a window and below it.
Rectangle {
    id: root

    required property FilesWindow files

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
            root.clear();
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
            onClicked: root.clear()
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
