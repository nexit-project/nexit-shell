import QtQuick

// The icons of the Desktop folder on the wallpaper. Dragging on empty space
// draws a rectangle that selects.
Item {
    id: root

    property alias free: bounds.area // room for icons
    readonly property DesktopModel icons: Files.desktop

    Binding {
        id: bounds
        property rect area
        target: root.icons
        property: "area"
        value: area
    }

    FilesDrop {
        anchors.fill: parent
        dir: root.icons.path
        own: true
        onDropped: Files.dropOnDesktop(Stage.carrier.paths, Stage.carrier.from, Stage.carrier.spot, Stage.carrier.copying)
    }
    MouseArea {
        property point from
        property var before: []
        property bool ready: false

        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onPressed: mouse => {
            const more = mouse.modifiers & (Qt.ControlModifier | Qt.MetaModifier);
            Files.activateDesktop();
            if (!more)
                root.icons.clearSelection();
            ready = mouse.button === Qt.LeftButton;
            from = Qt.point(mouse.x, mouse.y);
            before = more ? root.icons.selectedPaths() : [];
            if (!ready)
                Stage.openFilesMenu(null, true, mapToItem(null, mouse.x, mouse.y));
        }
        onPositionChanged: mouse => {
            if (!ready || !band.visible && Math.hypot(mouse.x - from.x, mouse.y - from.y) < 3)
                return;
            band.x = Math.min(from.x, mouse.x);
            band.y = Math.min(from.y, mouse.y);
            band.width = Math.abs(mouse.x - from.x);
            band.height = Math.abs(mouse.y - from.y);
            band.visible = true;
            root.icons.selectIn(Qt.rect(band.x, band.y, band.width, band.height), before);
        }
        onReleased: band.visible = false
        onCanceled: band.visible = false
    }

    Repeater {
        model: root.icons
        Item {
            id: cell
            required property var entry
            required property bool selected
            required property point spot

            property bool _ready: false
            component Glide: NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOutCubic }

            x: spot.x
            y: spot.y
            width: 100
            height: 104
            Behavior on x { enabled: cell._ready; Glide {} }
            Behavior on y { enabled: cell._ready; Glide {} }
            Component.onCompleted: _ready = true

            GlassCover {
                anchors.fill: parent
            }
            IconTile {
                id: tile
                width: parent.width
                height: implicitHeight
                opacity: Stage.carrier?.active && Stage.carrier.from === cell.entry.path ? 0.45 : 1
                entry: cell.entry
                selected: cell.selected || drop.over
                focused: Files.desktopActive || drop.over
                onWallpaper: true
                iconSize: 60
                owner: root.icons
                renaming: root.icons.renaming === cell.entry.path
            }
            FileArea {
                anchors.fill: tile
                entry: cell.entry
                selected: cell.selected
                renaming: tile.renaming
                tile: tile
            }
            FilesDrop {
                id: drop
                anchors.fill: tile
                enabled: cell.entry.isDir
                dir: cell.entry.path
            }
        }
    }

    Rectangle {
        id: band
        visible: false
        color: "#33ffffff"
        radius: 2
        border.width: 1
        border.color: "#ccffffff"
    }
}
