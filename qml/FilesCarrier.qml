import QtQuick

// The files that are dragged, at the pointer and above everything.
Item {
    id: root

    property var paths: []
    property string from            // the one that was grabbed
    property bool copying: false    // Alt was held as they were dropped
    property point spot             // where an icon dropped on the desktop goes
    readonly property bool active: load.Drag.active

    property var _entries: []
    property var _tile: null        // an icon of the desktop is dragged as it is
    property point _grip

    function start(entries: var, entry: var, at: point, tile: var, grip: point) {
        _entries = entries;
        paths = entries.map(e => e.path);
        from = entry.path;
        _tile = tile ? entry : null;
        _grip = grip;
        move(at);
        load.Drag.active = true;
    }
    function move(at: point) {
        load.x = at.x;
        load.y = at.y;
    }
    function finish(copy: bool) {
        if (!active)
            return;
        copying = copy;
        spot = _tile ? Qt.point(load.x - _grip.x, load.y - _grip.y) : Qt.point(load.x - 50, load.y - 40);
        load.Drag.drop();
        from = "";
    }
    function cancel() {
        load.Drag.cancel();
        from = "";
    }

    Item {
        id: load
        visible: Drag.active
        width: 1
        height: 1

        Loader {
            active: root.active && root._tile !== null
            sourceComponent: IconTile {
                x: -root._grip.x
                y: -root._grip.y
                width: 100
                opacity: 0.8
                entry: root._tile
                selected: true
                focused: true
                iconSize: 60
                onWallpaper: true
            }
        }
        Loader {
            active: root.active && root._tile === null
            sourceComponent: Item {
                x: -28
                y: -28
                width: 76
                height: 64
                opacity: 0.85
                FileIcon {
                    visible: root._entries.length > 1
                    x: 8
                    y: 4
                    size: 52
                    thumbnail: false
                    entry: root._entries[1] ?? root._entries[0]
                }
                FileIcon {
                    x: 2
                    y: 8
                    size: 52
                    entry: root._entries[0]
                }
                Rectangle {
                    visible: root._entries.length > 1
                    x: parent.width - width - 2
                    width: number.implicitWidth + 12
                    height: number.implicitHeight + 2
                    radius: 10
                    color: "#ff3b30"
                    KText {
                        id: number
                        x: 6
                        y: 1
                        text: root._entries.length
                        size: 12
                        weight: Font.DemiBold
                        color: "#ffffff"
                    }
                }
            }
        }
    }
}
