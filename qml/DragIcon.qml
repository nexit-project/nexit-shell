import QtQuick
import QtWayland.Compositor

// What a program drags, at the pointer.
Item {
    WaylandQuickItem {
        id: icon
        property point offset
        surface: Sora.shell.dragIcon
        inputEventsEnabled: false
        visible: surface !== null
        x: Sora.shell.dragPoint.x + offset.x
        y: Sora.shell.dragPoint.y + offset.y
        Connections {
            target: icon.surface
            function onOffsetForNextFrame(by) { icon.offset = Qt.point(icon.offset.x + by.x, icon.offset.y + by.y); }
        }
    }
}
