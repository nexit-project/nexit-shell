import QtQuick

// Invisible grips along the inner edges (6 px) and corners (14 px).
Item {
    id: root

    required property TrackedWindow win
    readonly property real edge: 6
    readonly property real corner: 14

    component Grip: MouseArea {
        property int sx: 0
        property int sy: 0
        property point from
        property rect start
        property bool dragging: false

        preventStealing: true
        cursorShape: sx === 0 ? Qt.SizeVerCursor : sy === 0 ? Qt.SizeHorCursor : sx === sy ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor
        onPressed: mouse => {
            Sora.shell.focusWindow(root.win.windowId);
            from = mapToItem(null, mouse.x, mouse.y);
            dragging = false;
        }
        onPositionChanged: mouse => {
            const at = mapToItem(null, mouse.x, mouse.y);
            if (!dragging) {
                if (Math.hypot(at.x - from.x, at.y - from.y) <= 2)
                    return;
                dragging = true;
                from = at;
                start = root.win.rect;
                return;
            }
            Sora.shell.resizeFrom(root.win.windowId, start, sx, sy, Qt.point(at.x - from.x, at.y - from.y));
        }
    }

    Grip { sx: -1; width: root.edge; anchors { left: parent.left; top: parent.top; bottom: parent.bottom; topMargin: root.corner; bottomMargin: root.corner } }
    Grip { sx: 1; width: root.edge; anchors { right: parent.right; top: parent.top; bottom: parent.bottom; topMargin: root.corner; bottomMargin: root.corner } }
    Grip { sy: -1; height: root.edge * 0.6; anchors { top: parent.top; left: parent.left; right: parent.right; leftMargin: root.corner; rightMargin: root.corner } }
    Grip { sy: 1; height: root.edge; anchors { bottom: parent.bottom; left: parent.left; right: parent.right; leftMargin: root.corner; rightMargin: root.corner } }
    Grip { sx: -1; sy: -1; width: root.corner; height: root.corner * 0.6; anchors { left: parent.left; top: parent.top } }
    Grip { sx: 1; sy: -1; width: root.corner; height: root.corner * 0.6; anchors { right: parent.right; top: parent.top } }
    Grip { sx: -1; sy: 1; width: root.corner; height: root.corner; anchors { left: parent.left; bottom: parent.bottom } }
    Grip { sx: 1; sy: 1; width: root.corner; height: root.corner; anchors { right: parent.right; bottom: parent.bottom } }
}
