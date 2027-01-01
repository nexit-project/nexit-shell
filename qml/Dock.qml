import QtQuick

// The Dock: pinned apps │ other running apps │ folders, minimized windows,
// Trash. Icons grow around the pointer.
Item {
    id: root

    readonly property real bottomMargin: 8
    readonly property real padding: 6
    readonly property real maxScale: 1.7
    readonly property real barHeight: dockModel.iconSize + padding * 2
    readonly property real iconBottom: height - bottomMargin - padding

    readonly property DockModel slots: dockModel
    property bool menuOpen: false
    property string dragging        // id of the app that is dragged
    property point dragAt
    property bool removing: false
    property DockEntry hovered: null

    height: bottomMargin + padding + dockModel.iconSize * maxScale + 52

    // Where a window flies to: its tile, else its app, else the bottom centre.
    function tileRect(key: string, appId: string): rect {
        let found = null;
        for (let i = 0; i < tiles.count; ++i) {
            const t = tiles.itemAt(i), e = t?.entry;
            if (!e || e.kind === "separator")
                continue;
            if (e.key === key) {
                found = t;
                break;
            }
            if (e.key === "app:" + appId)
                found = t;
        }
        // Where the tile will be, even if it is still making room for itself.
        const e = found?.entry, size = e ? dockModel.iconSize * e.scale : 48;
        const at = mapToItem(null, e ? dockModel.baseLeft + e.left + 3 : width / 2 - 24, e ? iconBottom - size : height - 64);
        return Qt.rect(at.x, at.y, size, size);
    }

    DockModel {
        id: dockModel
        shell: Sora.shell
        availableWidth: root.width
        trashFull: Files.trashFull
        onPlaceWanted: name => Files.openPlace(name)
        onEmptyTrashWanted: Files.emptyTrash()
        hover: hoverAmount.value
        removingAppId: root.removing ? root.dragging : ""
    }
    QtObject {
        id: hoverAmount
        property bool on: false
        property real t: on ? 1 : 0
        readonly property real value: Sora.easeOutCubic(t)
        Behavior on t { NumberAnimation { duration: hoverAmount.on ? 160 : 240 } }
    }

    // The bar with the grown icons above it, so moving between tall icons
    // never leaves the Dock.
    Item {
        x: dockModel.barLeft
        width: dockModel.barWidth
        height: root.padding + dockModel.tallest + 6
        y: root.height - root.bottomMargin - height

        HoverHandler {
            id: pointer
            onPointChanged: {
                if (!hovered || root.menuOpen || root.dragging)
                    return;
                dockModel.pointerX = parent.mapToItem(root, point.position).x - dockModel.baseLeft;
                root.hovered = dockModel.entryAt(dockModel.pointerX);
                hoverAmount.on = true;
            }
            onHoveredChanged: {
                if (!hovered && !root.menuOpen && !root.dragging)
                    hoverAmount.on = false;
            }
        }
        MouseArea {
            anchors.fill: parent // clicks beside an icon stay here
        }
        DropStop {}
    }
    GlassSurface {
        x: dockModel.barLeft
        width: dockModel.barWidth
        height: root.barHeight
        y: root.height - root.bottomMargin - height
        radius: dockModel.barRadius
        blurSigma: 26
        elevation: 0.8
    }

    Repeater {
        id: tiles
        model: dockModel
        DockTile {
            dock: root
            dockModel: root.slots
        }
    }

    // The name over the icon.
    DockLabel {
        readonly property DockEntry entry: root.hovered
        visible: entry !== null && hoverAmount.value > 0.5 && !root.menuOpen && !root.dragging
        text: entry?.label ?? ""
        x: entry ? dockModel.baseLeft + entry.left + entry.width / 2 - width / 2 : 0
        y: root.iconBottom - dockModel.iconSize * (entry?.scale ?? 1) - 12 - height
    }

    // Let go outside: it dissolves.
    AppIcon {
        id: poof
        size: dockModel.iconSize
        visible: vanish.running
        ParallelAnimation {
            id: vanish
            NumberAnimation { target: poof; property: "scale"; from: 1; to: 1.5; duration: 260; easing.type: Easing.OutCubic }
            NumberAnimation { target: poof; property: "opacity"; from: 0.7; to: 0; duration: 260 }
        }
    }

    // The icon that follows the pointer.
    Column {
        readonly property real size: dockModel.iconSize * (root.removing ? 1 : root.maxScale)
        visible: root.dragging !== ""
        opacity: root.removing ? 0.7 : 1
        spacing: 6
        x: root.dragAt.x - width / 2
        y: root.dragAt.y - size / 2
        AppIcon {
            anchors.horizontalCenter: parent.horizontalCenter
            size: parent.size
            renderSize: dockModel.iconSize * root.maxScale
            iconName: root.dragging ? Sora.shell.app(root.dragging).iconName ?? "" : ""
        }
        DockLabel {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.removing
            text: "Remove"
        }
    }

    function dragStart(entry: DockEntry, at: point) {
        hoverAmount.on = true;
        dragging = entry.appId;
        dragAt = at;
        removing = false;
    }
    function dragMove(at: point) {
        if (!dragging)
            return;
        // Pulled well above the bar: "Remove". The file manager stays.
        removing = at.y < height - bottomMargin - barHeight - dockModel.iconSize * 1.2 && !Sora.shell.app(dragging).persistent;
        dragAt = at;
        dockModel.pointerX = at.x - dockModel.baseLeft;
        if (!removing)
            dockModel.dragTo(dragging, dockModel.pointerX);
    }
    function dragEnd() {
        const id = dragging, gone = removing;
        if (!id)
            return;
        dragging = "";
        removing = false;
        if (gone) {
            poof.iconName = Sora.shell.app(id).iconName ?? "";
            poof.x = dragAt.x - poof.width / 2;
            poof.y = dragAt.y - poof.height / 2;
            vanish.restart();
            Sora.shell.unpin(id);
        }
        if (gone || !pointer.hovered)
            hoverAmount.on = false;
    }
    function showMenu(tile: Item) {
        const key = tile.entry.key;
        menuOpen = true;
        hoverAmount.on = false;
        Stage.menus.open({
            items: dockModel.menuFor(key),
            anchor: tile.mapToItem(null, tile.width / 2, -12),
            above: true,
            align: "center",
            done: action => {
                menuOpen = false;
                if (action)
                    dockModel.menuAction(key, action);
            }
        });
    }
}
