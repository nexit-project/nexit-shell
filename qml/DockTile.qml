import QtQuick

Item {
    id: root

    required property DockEntry entry
    required property var dock
    required property DockModel dockModel

    readonly property bool separator: entry.kind === "separator"
    readonly property real rest: 1 - dockModel.glide
    readonly property real grown: entry.fresh ? 1 - rest : 1
    readonly property real size: entry.removing ? 0 : dockModel.iconSize * entry.scale * grown
    // Its picture is drawn by the drag, or is a window on its way.
    readonly property bool empty: entry.kind === "app" && entry.appId === dock.dragging || !!Stage.inFlight[entry.key]

    x: dockModel.baseLeft + entry.left + entry.shift * rest + (separator ? entry.width / 2 - 0.5 : 3 + dockModel.iconSize * entry.scale * (1 - grown) / 2)
    y: separator ? dock.iconBottom - dockModel.iconSize * 0.12 - height : dock.iconBottom - size
    width: separator ? 1 : size
    height: separator ? dockModel.iconSize * 0.76 * grown : size

    Rectangle {
        anchors.fill: parent
        visible: root.separator
        color: Theme.dark ? "#38ffffff" : "#38000000"
    }
    Rectangle {
        // It runs.
        visible: root.entry.running && !root.entry.removing
        width: 4
        height: 4
        radius: 2
        x: root.width / 2 - 2
        y: root.height + root.dock.padding - 6
        color: Theme.dark ? "#ccffffff" : "#b3000000"
    }
    MouseArea {
        id: mouse
        property point from
        property bool dragging: false

        anchors.fill: parent
        enabled: !root.separator
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        preventStealing: true
        onPressed: event => {
            from = mapToItem(root.dock, event.x, event.y);
            dragging = false;
        }
        onPositionChanged: event => {
            if (root.entry.kind !== "app" || !root.entry.pinned && !dragging || !(event.buttons & Qt.LeftButton))
                return;
            const at = mapToItem(root.dock, event.x, event.y);
            if (!dragging) {
                if (Math.hypot(at.x - from.x, at.y - from.y) <= 2)
                    return;
                dragging = true;
                root.dock.dragStart(root.entry, at);
                return;
            }
            root.dock.dragMove(at);
        }
        onReleased: event => {
            if (dragging)
                root.dock.dragEnd();
            else if (!containsMouse)
                return;
            else if (event.button === Qt.RightButton)
                root.dock.showMenu(root);
            else
                root.dockModel.tap(root.entry.key);
        }
        onCanceled: root.dock.dragEnd()
    }

    Item {
        // Files that a program drags can be let go here.
        id: drop
        readonly property bool takes: root.entry.kind === "trash" || root.entry.kind === "folder"
        readonly property bool over: takes && !!Sora.shell.dragging && contains(mapFromItem(null, Sora.shell.dragPoint))
        anchors.fill: parent
        Connections {
            target: drop.takes ? Sora.shell : null
            ignoreUnknownSignals: true
            function onDropped() {
                if (drop.over)
                    Sora.shell.performMenuAction("files", root.entry.kind === "trash" ? "drop_on_trash" : "drop_on_downloads");
            }
        }
    }
    Item {
        id: hop
        property real t: 0
        readonly property bool wanted: root.entry.bouncing

        width: root.width
        height: root.height
        visible: !root.empty && !root.separator && root.size > 0
        scale: drop.over ? 1.15 : 1
        Behavior on scale { NumberAnimation { duration: Theme.fast } }
        y: -root.dockModel.iconSize * 0.6 * 4 * t * (1 - t) // as gravity would

        onWantedChanged: if (wanted && !jump.running) jump.start()
        Component.onCompleted: if (wanted) jump.start()
        NumberAnimation {
            id: jump
            target: hop
            property: "t"
            from: 0
            to: 1
            duration: 560
            // It always lands, never stops in the air.
            onFinished: {
                hop.t = 0;
                if (hop.wanted)
                    Qt.callLater(() => jump.start());
            }
        }

        AppIcon {
            visible: root.entry.kind !== "minimized" && !root.separator
            size: root.size
            renderSize: root.entry.scale > 1 ? root.dockModel.iconSize * root.dock.maxScale : root.dockModel.iconSize
            iconName: root.entry.iconName
        }
        Loader {
            anchors.fill: parent
            active: root.entry.kind === "minimized"
            sourceComponent: MinimizedThumb {
                windowId: root.entry.windowId
                iconName: root.entry.iconName
                size: root.size
            }
        }
    }
}
