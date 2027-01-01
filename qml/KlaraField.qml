import QtQuick

// A line to type in, with its name to the left.
Item {
    id: root

    property string label
    property string placeholder
    property bool secret: false
    property alias text: input.text
    property alias input: input
    signal edited()
    signal accepted()

    width: parent?.width ?? 0
    height: 28
    KText { width: 118; anchors.verticalCenter: parent.verticalCenter; horizontalAlignment: Text.AlignRight; text: root.label; size: 13 }
    Rectangle {
        x: 128
        width: parent.width - 128
        height: parent.height
        radius: 7
        color: Theme.field
        border.width: input.activeFocus ? 2 : 1
        border.color: input.activeFocus ? "#990a84ff" : Theme.ink(0x29)
        MouseArea { anchors.fill: parent; cursorShape: Qt.IBeamCursor; onPressed: input.forceActiveFocus() }
        KText { x: 9; anchors.verticalCenter: parent.verticalCenter; visible: input.text === ""; text: root.placeholder; size: 13; color: Theme.ink(0x59) }
        TextInput {
            id: input
            anchors.fill: parent
            anchors.leftMargin: 9
            anchors.rightMargin: 9
            verticalAlignment: TextInput.AlignVCenter
            clip: true
            activeFocusOnTab: true
            echoMode: root.secret ? TextInput.Password : TextInput.Normal
            passwordCharacter: "•"
            inputMethodHints: root.secret ? Qt.ImhSensitiveData | Qt.ImhNoPredictiveText : Qt.ImhNone
            selectByMouse: true
            color: Theme.text
            selectionColor: Qt.alpha(Theme.accent, 0.3)
            selectedTextColor: Theme.text
            font.pointSize: Theme.pt(13)
            onTextEdited: root.edited()
            Keys.onReturnPressed: root.accepted()
            Keys.onEnterPressed: root.accepted()
        }
    }
}
