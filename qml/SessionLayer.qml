import QtQuick

// The questions of the session, above everything: log out, restart, shut down.
Item {
    id: root

    readonly property var dialog: Session.dialog
    readonly property var buttons: dialog.buttons ?? []
    visible: dialog.number !== undefined
    onDialogChanged: if (visible) pop.restart()

    Rectangle {
        anchors.fill: parent
        color: "#33000000"
        GlassCover { anchors.fill: parent }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onWheel: wheel => wheel.accepted = true }
        DropStop {}
    }
    Rectangle {
        anchors.centerIn: parent
        width: 380
        height: column.height + 42
        radius: 18
        color: Theme.sheet
        NumberAnimation on scale { id: pop; from: 0.94; to: 1; duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOutBack }
        BoxShadow { z: -1; radius: 18; blurRadius: 30; offsetY: 12; color: "#66000000" }

        Column {
            id: column
            x: 22
            y: 22
            width: parent.width - 44
            spacing: 14
            KText { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; text: root.dialog.title ?? ""; size: 13; weight: Font.Bold }
            KText {
                width: parent.width
                visible: text !== ""
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: root.dialog.leaves ? Session.countdown : root.dialog.message ?? ""
                size: 11.5
                color: Theme.ink(0xb3)
            }
            Item {
                visible: !!root.dialog.leaves
                width: 20 + words.implicitWidth
                height: 15
                Rectangle {
                    width: 14
                    height: 14
                    radius: 4
                    color: Session.reopen ? Theme.accent : Theme.field
                    border.width: 1
                    border.color: Theme.ink(0x40)
                    KText { anchors.centerIn: parent; visible: Session.reopen; text: "✓"; size: 10; lineHeight: 10; color: "#ffffff" }
                }
                KText { id: words; x: 20; text: "Reopen windows when logging back in"; size: 12 }
                MouseArea { anchors.fill: parent; onClicked: Session.reopen = !Session.reopen }
            }
            Row {
                anchors.right: parent.right
                spacing: 8
                Repeater {
                    model: root.buttons.length
                    KlaraButton {
                        required property int index
                        text: root.buttons[index] ?? ""
                        primary: index === root.buttons.length - 1
                        onTapped: Session.answer(index)
                    }
                }
            }
        }
    }
}
