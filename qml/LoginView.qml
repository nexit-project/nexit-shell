import QtQuick

// The login and the lock screen: date and a big clock at the top, the person
// and the password at the bottom, over the plain wallpaper.
Item {
    id: root

    property var accounts: []       // one: that person; several: to choose from
    property int selected: 0
    property bool busy: false
    property string note            // instead of the password: nobody can log in
    property var actions: []
    readonly property bool many: accounts.length > 1

    signal submitted(int account, string password)
    signal acted(string action)

    property string _message
    property bool _caps: false

    function refuse(why: string) {
        _message = why;
        field.clear();
        shake.restart();
        field.forceActiveFocus();
    }
    function select(i: int) {
        if (busy)
            return;
        if (i !== selected) {
            field.clear();
            _message = "";
        }
        selected = i;
        field.forceActiveFocus();
    }
    function submit() {
        if (busy || !accounts.length)
            return;
        _message = "";
        submitted(selected, field.text);
    }
    Component.onCompleted: field.forceActiveFocus()
    Connections {
        // Typing works wherever the last click went.
        target: root.Window.window
        function onActiveFocusItemChanged() {
            if (!field.activeFocus)
                Qt.callLater(() => field.forceActiveFocus());
        }
    }

    component White: KText {
        weight: Font.Medium
        color: "#ffffff"
        shadow: true
    }

    LoginBackdrop { anchors.fill: parent }

    Column {
        readonly property real size: Math.max(56, Math.min(128, root.height * 0.135))
        readonly property date now: { Sora.clockText; return new Date(); }
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.height * 0.09
        White {
            anchors.horizontalCenter: parent.horizontalCenter
            text: parent.now.toLocaleDateString(Qt.locale("en_GB"), "dddd, d MMMM")
            size: Math.round(parent.size * 0.2)
            lineHeight: size * 1.05
            weight: Font.DemiBold
            color: "#e6ffffff"
        }
        White {
            anchors.horizontalCenter: parent.horizontalCenter
            text: parent.now.toLocaleTimeString(Qt.locale("en_GB"), "H:mm")
            size: Math.round(parent.size)
            lineHeight: size * 1.05
            letterSpacing: -size * 0.02
            weight: Font.DemiBold
            color: "#e6ffffff"
        }
    }

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.actions.length ? 96 : 56
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 26
            Repeater {
                model: root.accounts
                Column {
                    id: person
                    required property var modelData
                    required property int index
                    readonly property bool chosen: index === root.selected
                    spacing: 8
                    opacity: chosen ? 1 : 0.6
                    Behavior on opacity { NumberAnimation { duration: Theme.medium } }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: face.size + 10
                        height: width
                        radius: width / 2
                        color: "transparent"
                        border.width: 2
                        border.color: root.many && person.chosen ? "#ffffff" : "transparent"
                        BoxShadow { anchors.fill: face; radius: face.size / 2; blurRadius: 14; color: "#40000000" }
                        Avatar { id: face; anchors.centerIn: parent; size: root.many ? 60 : 72; account: person.modelData }
                        MouseArea { anchors.fill: parent; onClicked: root.select(person.index) }
                    }
                    White { anchors.horizontalCenter: parent.horizontalCenter; text: person.modelData.name; size: 15; weight: Font.DemiBold }
                }
            }
        }
        Item { width: 1; height: 12 }
        White {
            visible: root.note !== ""
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.note
            size: 13
        }
        Rectangle {
            visible: root.note === ""
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.horizontalCenterOffset: shake.by
            width: 196
            height: 30
            radius: 15
            color: "#4dffffff"
            border.width: 0.5
            border.pixelAligned: false
            border.color: "#40ffffff"
            SequentialAnimation {
                id: shake
                property real by: 0
                loops: 3
                NumberAnimation { target: shake; property: "by"; to: -9; duration: 35 }
                NumberAnimation { target: shake; property: "by"; to: 9; duration: 70 }
                NumberAnimation { target: shake; property: "by"; to: 0; duration: 35 }
            }
            MouseArea { anchors.fill: parent; cursorShape: Qt.IBeamCursor; onPressed: field.forceActiveFocus() }
            White {
                x: 13
                anchors.verticalCenter: parent.verticalCenter
                visible: field.text === "" && !root.busy
                text: "Enter Password"
                size: 12.5
                color: "#b3ffffff"
                shadow: false
            }
            TextInput {
                id: field
                x: 13
                width: parent.width - 42
                height: parent.height
                verticalAlignment: TextInput.AlignVCenter
                clip: true
                readOnly: root.busy
                echoMode: TextInput.Password
                passwordCharacter: "•"
                inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                color: "#ffffff"
                font.pointSize: Theme.pt(17)
                font.letterSpacing: 1.5
                Keys.onPressed: event => {
                    // Nobody else says whether Caps Lock is on.
                    const c = event.text;
                    if (event.key === Qt.Key_CapsLock)
                        root._caps = !root._caps;
                    else if (c.length === 1 && c.toUpperCase() !== c.toLowerCase())
                        root._caps = (c === c.toUpperCase()) !== !!(event.modifiers & Qt.ShiftModifier);
                    switch (event.key) {
                    case Qt.Key_Return:
                    case Qt.Key_Enter:
                        if (!event.isAutoRepeat)
                            root.submit();
                        break;
                    case Qt.Key_Escape:
                        if (!root.busy)
                            clear();
                        break;
                    case Qt.Key_Left:
                    case Qt.Key_Right:
                        if (!root.many || text !== "")
                            return;
                        root.select((root.selected + (event.key === Qt.Key_Left ? -1 : 1) + root.accounts.length) % root.accounts.length);
                        break;
                    default: return;
                    }
                    event.accepted = true;
                }
            }
            Spinner { visible: root.busy; anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter }
            Rectangle {
                visible: !root.busy && field.text !== ""
                anchors.right: parent.right
                anchors.rightMargin: 4
                anchors.verticalCenter: parent.verticalCenter
                width: 22
                height: 22
                radius: 11
                color: "#59ffffff"
                Glyph { anchors.centerIn: parent; name: "go"; size: 20; color: "#ffffff" }
                MouseArea { anchors.fill: parent; onClicked: root.submit() }
            }
        }
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 420
            height: 40
            White { y: 8; anchors.horizontalCenter: parent.horizontalCenter; text: root._message || (root._caps ? "Caps Lock is on" : ""); size: 12 }
        }
    }
    LoginActions {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 26
        actions: root.actions
        onChosen: action => root.acted(action)
    }
}
