import QtQuick

// Makes the item of a file select, open, drag and show its menu.
MouseArea {
    id: root

    required property var entry
    property FilesWindow win: null  // null: on the desktop
    property int column: -1         // in the Columns view
    property bool selected: false
    property bool renaming: false
    property Item tile: null        // on the desktop: what is dragged as it is

    property point _from
    property bool _kept: false      // pressed while selected: maybe a drag of all
    property bool _ready: false
    property bool _dragging: false

    function _select(toggle: bool, range: bool) {
        if (win)
            win.click(entry.path, column, toggle, range);
        else
            Files.desktop.click(entry.path, toggle, range);
    }

    acceptedButtons: Qt.LeftButton | Qt.RightButton
    preventStealing: true
    enabled: !renaming

    onPressed: mouse => {
        const at = mapToItem(null, mouse.x, mouse.y);
        _from = at;
        _kept = _ready = _dragging = false;
        if (!win)
            Files.activateDesktop();
        if (mouse.button === Qt.RightButton) {
            if (win?.choosing)
                return;
            if (!selected)
                _select(false, false);
            Stage.openFilesMenu(win, false, at);
            return;
        }
        if (Stage.isDoubleClick(entry.path, at)) {
            Files.open(entry.path, win);
            return;
        }
        _ready = true;
        const toggle = mouse.modifiers & (Qt.ControlModifier | Qt.MetaModifier), range = mouse.modifiers & Qt.ShiftModifier;
        if (selected && !toggle && !range)
            _kept = true;
        else
            _select(toggle, range);
    }
    onPositionChanged: mouse => {
        const at = mapToItem(null, mouse.x, mouse.y);
        if (_dragging) {
            Stage.carrier.move(at);
            return;
        }
        if (!_ready || win?.choosing || Math.hypot(at.x - _from.x, at.y - _from.y) <= 3)
            return;
        const all = Files.selection(win);
        _dragging = true;
        Stage.carrier.start(all.some(e => e.path === entry.path) ? all : [entry], entry, at, tile !== null, tile ? tile.mapFromItem(null, _from.x, _from.y) : Qt.point(0, 0));
    }
    onReleased: mouse => {
        if (_dragging) {
            _dragging = false;
            Stage.carrier.finish(mouse.modifiers & Qt.AltModifier);
        } else if (_kept && mouse.button === Qt.LeftButton) {
            _select(false, false);
        }
    }
    onCanceled: {
        if (_dragging)
            Stage.carrier.cancel();
        _dragging = false;
    }
    Component.onDestruction: if (_dragging) Stage.carrier.cancel()
}
