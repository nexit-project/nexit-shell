import QtQuick

// The layer that shows one glass menu at a time. `open` takes: items, anchor
// (in the window), above, align (start, center, end), top (the band left free
// for the Pane), left and right (the neighbours), done(action id or "").
Item {
    id: root

    property var _request: null
    property int _count: 0
    property var _last: ({items: [], anchor: Qt.point(0, 0)}) // also while it fades out

    readonly property bool active: _request !== null
    onActiveChanged: Sora.menuOpen = active

    function open(request: var) {
        close();
        ++_count;
        _request = _last = request;
    }
    function close(action: var) {
        const r = _request;
        if (!r)
            return;
        _request = null;
        r.done?.(action ?? "");
    }

    MouseArea {
        anchors.fill: parent
        anchors.topMargin: root._last.top ?? 0
        enabled: root.active
        acceptedButtons: Qt.AllButtons
        onPressed: root.close()
    }
    Loader {
        id: loader
        active: root.active || fading.running
        enabled: root.active
        opacity: root.active ? 1 : 0
        Behavior on opacity {
            enabled: !root.active
            NumberAnimation { id: fading; duration: 180 }
        }
        sourceComponent: GlassMenuPanel {
            id: panel
            readonly property var request: root._last
            readonly property bool above: !!request.above
            property real t: 0
            readonly property int generation: root._count

            items: request.items
            maxHeight: root.height
            onLeftPressed: request.left?.()
            onRightPressed: request.right?.()
            onSelected: id => root.close(id)
            onDismissed: root.close()

            x: {
                const w = request.align === "center" ? width / 2 : request.align === "end" ? width : 0;
                return Math.max(6, Math.min(request.anchor.x - w, root.width - width - 6));
            }
            y: Math.max(0, Math.min(above ? request.anchor.y - height : request.anchor.y, root.height - height))
            opacity: t
            transform: Translate { y: (1 - panel.t) * (panel.above ? 4 : -4) }
            onGenerationChanged: rise.restart()
            NumberAnimation on t { id: rise; from: 0; to: 1; duration: Theme.fast; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOutCubic }
        }
    }
}
