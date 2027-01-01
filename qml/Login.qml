import QtQuick

// `klara --login`: who is it? On a new computer first: who are you?
Window {
    id: root
    width: 1440
    height: 900
    visibility: Qt.application.arguments.includes("--fullscreen") ? Window.FullScreen : Window.Windowed
    title: "Klara Login"
    color: "#000000"

    Loader {
        anchors.fill: parent
        active: Greeter.state !== "wait"
        sourceComponent: Greeter.state === "setup" ? setup : login
    }
    Component {
        id: setup
        SetupView {}
    }
    Component {
        id: login
        LoginView {
            id: view
            accounts: Greeter.accounts
            selected: Greeter.last
            busy: Greeter.busy
            note: Greeter.state === "broken" ? "The login service is not running." : ""
            actions: Greeter.sleeps ? ["sleep", "restart", "shutdown"] : ["restart", "shutdown"]
            onSubmitted: (account, password) => Greeter.login(account, password)
            onActed: action => Greeter.power(action)
            Connections {
                target: Greeter
                function onRefused(why) { view.refuse(why); }
            }
        }
    }
}
