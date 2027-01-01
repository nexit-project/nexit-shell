import QtQuick

// The name of a file while it is changed. Return and a click beside it take
// the new name, Esc keeps the old one.
Rectangle {
    id: root

    required property var entry
    required property var owner     // its `endRename` closes this
    property real size: 12
    property int weight: Font.Normal
    property bool centered: true
    property real most: 1000        // wide

    property bool _done: false

    function commit() {
        if (_done)
            return;
        _done = true;
        if (Files.rename(entry.path, input.text)) {
            owner.endRename();
            return;
        }
        _done = false;
        input.forceActiveFocus();
    }

    width: Math.min(most, Math.ceil(input.contentWidth) + 12)
    height: Math.round(size * 1.2) + 6
    radius: 3
    color: Theme.field
    border.width: 2
    border.color: Theme.accent

    TextInput {
        id: input
        anchors.fill: parent
        anchors.leftMargin: 5
        anchors.rightMargin: 5
        clip: contentWidth > width
        font.pointSize: Theme.pt(root.size)
        font.weight: root.weight
        font.letterSpacing: -0.1
        color: Theme.text
        selectionColor: Qt.alpha(Theme.accent, 0.3)
        selectedTextColor: Theme.text
        selectByMouse: true
        verticalAlignment: TextInput.AlignVCenter
        horizontalAlignment: root.centered ? TextInput.AlignHCenter : TextInput.AlignLeft
        onActiveFocusChanged: if (!activeFocus) root.commit()
        Keys.onReturnPressed: root.commit()
        Keys.onEnterPressed: root.commit()
        Keys.onEscapePressed: {
            root._done = true;
            root.owner.endRename();
        }
        Component.onCompleted: {
            text = root.entry.name;
            forceActiveFocus();
            select(0, root.entry.stem.length);
        }
    }
}
