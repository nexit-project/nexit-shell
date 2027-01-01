import QtQuick

// The panel in the middle of the screen: About, Help, Force Quit or Wallpaper. A click
// beside it, Esc or Return closes it.
Item {
    id: root

    readonly property string kind: Sora.panel
    readonly property var app: Sora.panelApp
    readonly property bool ours: !app.id || !!app.about

    visible: kind !== ""
    onKindChanged: {
        if (kind === "")
            return;
        pop.restart();
        sheet.forceActiveFocus();
    }

    component Line: Item {
        id: line
        property string label
        property string value
        width: parent?.width ?? 0
        height: 18.4
        KText { y: 2; width: 70; horizontalAlignment: Text.AlignRight; text: line.label; size: 12; color: Theme.muted }
        KText { x: 80; y: 2; width: parent.width - 80; text: line.value; size: 12 }
    }

    Rectangle {
        anchors.fill: parent
        color: "#33000000"
        GlassCover {
            anchors.fill: parent
        }
        MouseArea {
            anchors.fill: parent
            onClicked: Sora.closePanel()
        }
    }
    Rectangle {
        id: sheet
        anchors.centerIn: parent
        width: root.kind === "wallpaper" ? Math.min(694, root.width - 48) : root.kind === "help" ? 420 : root.kind === "about" ? 320 : 340
        height: column.height + 40
        radius: 18
        color: Theme.sheet
        focus: true
        NumberAnimation on scale { id: pop; from: 0.94; to: 1; duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOutBack }
        Keys.onEscapePressed: Sora.closePanel()
        Keys.onReturnPressed: if (root.kind !== "force_quit") Sora.closePanel()
        Keys.onEnterPressed: if (root.kind !== "force_quit") Sora.closePanel()

        BoxShadow { z: -1; radius: 18; blurRadius: 30; offsetY: 12; color: "#66000000" }
        MouseArea {
            anchors.fill: parent
        }
        Column {
            id: column
            x: 22
            y: 22
            width: parent.width - 44

            Item {
                visible: root.kind === "about"
                width: parent.width
                height: (root.app.id ? 72 : 64) + 12
                KlaraLogo { visible: !root.app.id; anchors.horizontalCenter: parent.horizontalCenter; size: 64; color: Theme.accent }
                AppIcon { visible: !!root.app.id; anchors.horizontalCenter: parent.horizontalCenter; size: 72; iconName: root.app.iconName ?? "" }
            }
            KText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                size: 13
                weight: Font.Bold
                text: root.kind === "about" ? root.app.name ?? "Klara Desktop Suite" : root.kind === "help" ? "Klara Help" : root.kind === "wallpaper" ? "Wallpaper" : "Force Quit Applications"
            }
            Item { width: 1; height: 6; visible: message.visible }
            KText {
                id: message
                visible: text !== ""
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                size: 11.5
                color: Theme.ink(0xb3)
                text: root.kind === "about" ? (root.app.id ? root.app.about ?? "" : "The desktop of nexit.")
                    : root.kind === "help" ? "Super is the key with the logo, between Ctrl and Alt."
                    : root.kind === "wallpaper" ? "Photos from Unsplash carry the name of their photographer."
                    : "If an app does not respond, choose it and click Force Quit. Unsaved changes are lost."
            }
            Item { width: 1; height: 14 }

            Column {
                visible: root.kind === "about" && root.ours
                width: parent.width
                Line { label: "Version"; value: Sora.version }
                Line { label: "Author"; value: "Ivan Ivanov" }
                Line { label: "Email"; value: "me@ivanov.pro" }
                Line { label: "License"; value: "Mozilla Public License 2.0" }
            }
            ListView {
                visible: root.kind === "help"
                width: parent.width
                height: 360
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: root.kind === "help" ? Sora.helpLines() : []
                delegate: Item {
                    id: help
                    required property var modelData
                    readonly property bool head: !modelData.keys
                    width: ListView.view.width
                    height: head ? 29.6 : 18.4
                    KText { y: help.head ? 10 : 2; text: help.modelData.label; size: help.head ? 13 : 12; weight: help.head ? Font.Bold : Font.Normal }
                    KText { y: 2; anchors.right: parent.right; anchors.rightMargin: 8; text: help.modelData.keys ?? ""; size: 12; color: Theme.muted }
                }
            }
            Flickable {
                id: pictures
                visible: root.kind === "wallpaper"
                width: parent.width
                height: Math.min(grid.height, root.height - 260)
                contentHeight: grid.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                Grid {
                    id: grid
                    columns: Math.max(1, Math.floor((pictures.width + 14) / 166))
                    spacing: 14
                    Repeater {
                        model: pictures.visible ? Sora.wallpapers : []
                        Item {
                            id: choice
                            required property var modelData
                            width: 152
                            height: 118
                            Rectangle {
                                width: 152
                                height: 97
                                radius: 11
                                color: "transparent"
                                border.width: 3
                                border.color: choice.modelData.chosen ? Theme.accent : "transparent"
                                Image {
                                    anchors.fill: parent
                                    anchors.margins: 6
                                    asynchronous: true
                                    fillMode: Image.PreserveAspectCrop
                                    sourceSize.width: 280 * Screen.devicePixelRatio
                                    source: choice.modelData.picture
                                }
                            }
                            KText { y: 101; width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: choice.modelData.name; size: 12 }
                            MouseArea { anchors.fill: parent; onClicked: Sora.chooseWallpaper(choice.modelData.id) }
                        }
                    }
                }
            }
            Rectangle {
                id: quitList
                property string picked
                readonly property var apps: {
                    Sora.revision;
                    return root.kind === "force_quit" ? Sora.shell.quittableApps() : [];
                }
                readonly property string valid: apps.some(a => a.id === picked) ? picked : ""
                visible: root.kind === "force_quit"
                width: parent.width
                height: 200
                radius: 8
                color: Theme.field
                border.width: 1
                border.color: Theme.ink(0x1f)
                KText { anchors.centerIn: parent; visible: quitList.apps.length === 0; text: "No apps are running."; size: 13; color: Theme.muted }
                ListView {
                    anchors.fill: parent
                    anchors.margins: 5
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: quitList.apps
                    delegate: Rectangle {
                        id: row
                        required property var modelData
                        readonly property bool picked: modelData.id === quitList.valid
                        width: ListView.view.width
                        height: 30
                        radius: 5
                        color: picked ? Theme.accent : "transparent"
                        AppIcon { x: 8; y: 5; size: 20; iconName: row.modelData.iconName }
                        KText { x: 36; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 44; elide: Text.ElideRight; text: row.modelData.name; size: 13; color: row.picked ? "#ffffff" : Theme.text }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: quitList.picked = row.modelData.id
                        }
                    }
                }
            }
            Item { width: 1; height: 18 }
            Row {
                anchors.right: parent.right
                spacing: 8
                KlaraButton { visible: root.kind === "force_quit"; text: "Close"; onTapped: Sora.closePanel() }
                KlaraButton { visible: root.kind === "force_quit"; text: "Force Quit"; primary: true; enabled: quitList.valid !== ""; onTapped: Sora.shell.forceQuit(quitList.valid) }
                KlaraButton { visible: root.kind === "wallpaper"; text: "Other Picture…"; onTapped: Sora.browseWallpaper() }
                KlaraButton { visible: root.kind !== "force_quit"; text: "OK"; primary: true; onTapped: Sora.closePanel() }
            }
        }
    }
}
