import QtQuick

// Scrolls a Flickable with the wheel, and shows a thin bar while it moves.
Item {
    id: root

    required property Flickable view
    property bool across: false     // to the sides

    readonly property real _page: across ? view.width : view.height
    readonly property real _all: across ? view.contentWidth + view.leftMargin + view.rightMargin : view.contentHeight + view.topMargin + view.bottomMargin
    readonly property real _start: across ? view.originX - view.leftMargin : view.originY - view.topMargin
    readonly property real _at: (across ? view.contentX : view.contentY) - _start
    readonly property real _most: Math.max(0, _all - _page)

    function to(at: real) {
        const p = _start + Math.max(0, Math.min(_most, at));
        if (across)
            view.contentX = p;
        else
            view.contentY = p;
    }
    function glideTo(at: real) {
        glide.stop();
        glide.from = _at;
        glide.to = at;
        glide.start();
    }
    property real _way
    on_WayChanged: if (glide.running) to(_way)
    NumberAnimation { id: glide; target: root; property: "_way"; duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOutCubic }
    on_AtChanged: if (_most > 0) { bar.opacity = 1; rest.restart(); }

    anchors.fill: view

    component Wheel: WheelHandler {
        property bool sideways: false
        signal turned(real px)
        target: null
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        orientation: sideways ? Qt.Horizontal : Qt.Vertical
        onWheel: event => {
            const px = sideways ? event.pixelDelta.x : event.pixelDelta.y, turn = sideways ? event.angleDelta.x : event.angleDelta.y;
            turned(px || turn / 120 * 53);
        }
    }
    Wheel {
        enabled: !root.across
        onTurned: px => root.to(root._at - px)
    }
    Wheel {
        enabled: root.across
        onTurned: px => root.to(root._at - px)
        sideways: true
    }
    Wheel {
        // A mouse has one wheel only: with Shift it turns to the sides.
        enabled: root.across
        onTurned: px => root.to(root._at - px)
        acceptedModifiers: Qt.ShiftModifier
    }

    Rectangle {
        id: bar
        readonly property real length: Math.max(18, root._page * root._page / Math.max(1, root._all))
        readonly property real place: root._most > 0 ? root._at / root._most * (root._page - length) : 0
        visible: root._most > 0 && opacity > 0
        opacity: 0
        color: "#66bcbcbc"
        x: root.across ? place : root.width - 6
        y: root.across ? root.height - 6 : place
        width: root.across ? length : 6
        height: root.across ? 6 : length
        Behavior on opacity { enabled: bar.opacity === 1; NumberAnimation { duration: 300 } }
        MouseArea {
            property real grip
            anchors.fill: parent
            preventStealing: true
            onPressed: mouse => grip = root.across ? mouse.x : mouse.y
            onPositionChanged: mouse => {
                const p = mapToItem(root, mouse.x, mouse.y);
                root.to(((root.across ? p.x : p.y) - grip) / Math.max(1, root._page - bar.length) * root._most);
            }
        }
        Timer {
            id: rest
            interval: 600
            onTriggered: bar.opacity = 0
        }
    }
}
