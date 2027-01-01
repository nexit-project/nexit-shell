import QtQuick

// A new computer: the account of the first person, who administers it.
Item {
    id: root

    property string _message

    Component.onCompleted: realName.input.forceActiveFocus()
    Connections {
        target: Greeter
        function onRefused(why) { root._message = why; }
    }
    function create() {
        _message = "";
        Greeter.setUp(realName.text, userName.text, password.text, again.text);
    }

    LoginBackdrop { anchors.fill: parent }
    Rectangle {
        anchors.centerIn: parent
        width: 460
        height: column.height + 56
        radius: 18
        color: Theme.sheet
        BoxShadow { z: -1; radius: 18; blurRadius: 30; offsetY: 12; color: "#66000000" }
        Column {
            id: column
            x: 32
            y: 28
            width: parent.width - 64
            spacing: 10
            enabled: !Greeter.busy
            Avatar {
                anchors.horizontalCenter: parent.horizontalCenter
                size: 64
                account: ({initials: realName.text.trim() ? realName.text.trim().split(/\s+/).map(w => w[0]).filter((c, i, all) => i === 0 || i === all.length - 1).join("").toUpperCase() : "?", color: 0})
            }
            KText { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: "Create Your Account"; size: 20; weight: Font.Bold }
            KText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: "You log in with it, and it can administer this computer."
                size: 12.5
                color: Theme.muted
            }
            Item { width: 1; height: 4 }
            KlaraField {
                id: realName
                label: "Full name"
                property string given: ""
                // The account name follows until it is typed by hand.
                onEdited: {
                    if (userName.text === given)
                        userName.text = given = Greeter.suggest(text);
                }
                onAccepted: userName.input.forceActiveFocus()
            }
            KlaraField { id: userName; label: "Account name"; onAccepted: password.input.forceActiveFocus() }
            KlaraField { id: password; label: "Password"; secret: true; onAccepted: again.input.forceActiveFocus() }
            KlaraField { id: again; label: "Again"; secret: true; onAccepted: root.create() }
            KText {
                width: parent.width
                visible: text !== ""
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: root._message
                size: 12
                color: "#ff453a"
            }
            Item {
                width: parent.width
                height: 34
                KlaraButton { anchors.right: parent.right; anchors.bottom: parent.bottom; primary: true; text: "Create Account"; onTapped: root.create() }
                Spinner { visible: Greeter.busy; anchors.bottom: parent.bottom; anchors.bottomMargin: 7; color: Theme.ink(0x80) }
            }
        }
    }
    LoginActions {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 26
        actions: ["restart", "shutdown"]
        onChosen: action => Greeter.power(action)
    }
}
