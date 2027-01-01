import QtQuick

// Moves its window when dragged (to an edge of the screen: snaps it) and zooms
// it on a double click.
MouseArea {
    id: root

    required property TrackedWindow win

    property point _last
    property bool _dragging: false
    property real _tapAt: 0
    property point _tapPos

    function _far(a: point, b: point): real {
        return Math.hypot(a.x - b.x, a.y - b.y);
    }

    preventStealing: true
    onPressed: mouse => {
        Sora.shell.focusWindow(win.windowId);
        _last = mapToItem(null, mouse.x, mouse.y);
        _dragging = false;
    }
    onPositionChanged: mouse => {
        const at = mapToItem(null, mouse.x, mouse.y);
        if (!_dragging) {
            if (_far(at, _last) <= 2)
                return;
            _dragging = true;
            _last = at;
            return;
        }
        const by = Qt.point(at.x - _last.x, at.y - _last.y);
        _last = at;
        Sora.shell.dragWindow(win.windowId, by, at);
    }
    onReleased: mouse => {
        if (_dragging) {
            _dragging = false;
            Sora.shell.endDrag(win.windowId);
            return;
        }
        const at = mapToItem(null, mouse.x, mouse.y), now = Date.now();
        if (now - _tapAt < 450 && _far(at, _tapPos) < 6) {
            _tapAt = 0;
            Sora.shell.toggleZoom(win.windowId);
            return;
        }
        _tapAt = now;
        _tapPos = at;
    }
    onCanceled: {
        if (_dragging)
            Sora.shell.endDrag(win.windowId, true);
        _dragging = false;
    }
}
