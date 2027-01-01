import QtQuick

// The contents of a program in its window, with the round corners of the
// window at the bottom. Its menus lie above, they may be larger.
Item {
    id: root

    property TrackedWindow win
    property real radius: 0
    property Client client: Sora.surfaceOf(win?.windowId ?? -1)
    property bool settled: true
    readonly property bool ownBar: client?.ownBar ?? false

    Connections {
        target: root.client
        function onMenuWanted(items, at) {
            const client = root.client;
            Stage.menus.open({items, anchor: root.mapToItem(null, at.x, at.y), done: id => client.menuDone(id)});
        }
    }

    // The shell says who has the keyboard.
    readonly property bool wantsKeys: win !== null && Sora.shell.focusedWindowId === win.windowId && !Sora.shell.desktopActive && !Sora.shell.takesKeyboard && !Stage.menus?.active
    onWantsKeysChanged: wantsKeys ? surface.forceActiveFocus() : surface.focus = false

    // Until the program has drawn all of a new size.
    Rectangle {
        anchors.fill: parent
        color: Theme.paper
        visible: !root.ownBar // it may be one that is not square
        bottomLeftRadius: root.radius
        bottomRightRadius: root.radius
    }
    Item {
        // Goes beyond the top, where no corners are to be cut, unless the
        // contents reach up to there.
        id: clipped
        readonly property real above: root.ownBar ? 0 : root.radius
        anchors.fill: parent
        anchors.topMargin: -above
        layer.enabled: root.radius > 0
        layer.effect: ShaderEffect {
            property real radius: root.radius
            property size size: Qt.size(width, height)
            fragmentShader: "qrc:/shaders/roundclip.frag.qsb"
        }
        Item {
            anchors.fill: parent
            anchors.topMargin: clipped.above
            clip: true
            ClientItem {
                id: surface
                x: -(root.client?.geometry.x ?? 0)
                y: -(root.client?.geometry.y ?? 0)
                client: root.client
                surface: root.client?.surface ?? null
                Component.onCompleted: if (root.wantsKeys) forceActiveFocus()
            }
        }
    }
    Repeater {
        model: root.client?.popups ?? []
        ClientItem {
            required property var modelData
            z: 1
            x: modelData.position.x - modelData.geometry.x
            y: modelData.position.y - modelData.geometry.y
            client: root.client
            surface: modelData.surface
        }
    }
}
