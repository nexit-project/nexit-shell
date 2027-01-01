import QtQuick

// A glass panel in the upper part of the screen with a field to type in, and
// what it finds below. A click beside it closes it.
Item {
    id: root

    property bool open: false
    property real panelWidth: 620
    property real fieldSize: 21
    property real fieldPadding: 15
    property string placeholder
    readonly property alias text: query.text
    readonly property real most: height * 0.62 - field.height // for what is below the field
    default property alias content: column.data

    signal moved(int by)
    signal accepted(bool control)
    signal escaped()
    signal closed()

    function clear() { query.clear(); }

    visible: open
    onVisibleChanged: {
        query.clear();
        if (visible)
            query.forceActiveFocus();
        else if (query.activeFocus) // nobody else has taken it
            Stage.desktop.forceActiveFocus();
    }

    GlassCover { anchors.fill: parent }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        onPressed: root.closed()
        onWheel: wheel => wheel.accepted = true
    }

    Item {
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * 0.16
        width: Math.min(root.panelWidth, parent.width - 40)
        height: field.height + column.height

        GlassSurface {
            anchors.fill: parent
            radius: 20
            blurSigma: 30
            solid: 0.72
            behind: Stage.desktop
        }
        MouseArea {
            anchors.fill: parent
            onPressed: query.forceActiveFocus()
        }
        Item {
            id: field
            width: parent.width
            height: Math.round(root.fieldSize * 1.2) + 2 * root.fieldPadding
            KText {
                x: 20
                anchors.verticalCenter: parent.verticalCenter
                visible: query.text === "" && query.preeditText === ""
                text: root.placeholder
                size: root.fieldSize
                color: Theme.muted
            }
            TextInput {
                id: query
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                verticalAlignment: TextInput.AlignVCenter
                clip: true
                color: Theme.text
                selectionColor: Qt.alpha(Theme.accent, 0.35)
                selectedTextColor: Theme.text
                selectByMouse: true
                font.pointSize: Theme.pt(root.fieldSize)
                font.letterSpacing: -0.1
                Keys.onPressed: event => {
                    switch (event.key) {
                    case Qt.Key_Down: root.moved(1); break;
                    case Qt.Key_Up: root.moved(-1); break;
                    case Qt.Key_Escape: root.escaped(); break;
                    case Qt.Key_Return:
                    case Qt.Key_Enter:
                        if (!event.isAutoRepeat)
                            root.accepted(event.modifiers & Qt.ControlModifier);
                        break;
                    default: return;
                    }
                    event.accepted = true;
                }
            }
        }
        Column {
            id: column
            y: field.height
            width: parent.width
        }
    }
}
