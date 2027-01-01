import QtQuick

// The icons on the wallpaper: a surface of Klara Files below all windows.
Item {
    id: root

    readonly property Client client: Sora.shell.desktopClient ?? null
    readonly property bool wantsKeys: !!Sora.shell.desktopActive && !Sora.shell.takesKeyboard && !Stage.menus?.active
    onWantsKeysChanged: wantsKeys ? surface.forceActiveFocus() : surface.focus = false

    Connections {
        target: root.client
        function onMenuWanted(items, at) {
            const client = root.client;
            Stage.menus.open({items, anchor: root.mapToItem(null, at.x, at.y), done: id => client.menuDone(id)});
        }
    }
    GlassCover {
        readonly property rect part: root.client?.extent ?? Qt.rect(0, 0, 0, 0)
        visible: part.width > 0
        x: part.x
        y: part.y
        width: part.width
        height: part.height
    }
    ClientItem {
        id: surface
        client: root.client
        surface: root.client?.surface ?? null
        Component.onCompleted: if (root.wantsKeys) forceActiveFocus()
    }
}
