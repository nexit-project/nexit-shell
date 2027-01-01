import QtQuick

// One window with its chrome, its shadow and all of its transitions:
//   new            springs in (scale and fade)
//   closed         a ghost shrinks and fades
//   minimized      a picture of it flows into its Dock tile, and back
//   zoom, fullscreen, snap   a spring between the old and the new rect
//   drag, resize   follows the pointer
//   Spread         is scaled into its slot, without a new layout
Item {
    id: root

    required property TrackedWindow win
    property bool focused: false
    property real slide: 0          // from its Workspace to the current one
    property real spread: 0         // 0 normal, 1 spread out
    property var slot               // its place in the Spread, if it takes part
    property bool spreading: false
    property real aside: 0          // 1: gone to the nearest edge, the desktop shows
    property bool revealTitle: false

    signal gone()

    // normal, capturing, minimizing, minimized, restoring, closing
    property string phase: win.minimized ? "minimized" : "normal"
    property rect _from
    property rect _frozenTile
    property bool _hasSnapshot: false

    readonly property string tileKey: "win:" + win.windowId
    readonly property rect shownRect: {
        const r = win.rect;
        if (!geometry.running)
            return r;
        const k = geometry.value, f = _from;
        return Qt.rect(f.x + (r.x - f.x) * k, f.y + (r.y - f.y) * k, f.width + (r.width - f.width) * k, f.height + (r.height - f.height) * k);
    }
    readonly property real shown: Math.max(0, Math.min(1, appear.value))
    readonly property real dim: spreading && !slot ? Math.max(0, Math.min(1, 1 - spread)) : 1
    readonly property bool settled: phase === "normal" && shown >= 0.999 && !geometry.running && !spreading && slide === 0 && aside === 0

    // To the left or right; one in the middle of the screen goes down.
    readonly property point away: {
        const r = shownRect, c = r.x + r.width / 2, peek = 14;
        if (r.width > width * 0.9)
            return Qt.point(0, height - peek - r.y);
        return c < width / 2 ? Qt.point(peek - r.x - r.width, 0) : Qt.point(width - peek - r.x, 0);
    }

    z: win.z
    Component.onCompleted: {
        if (win.initial)
            appear.value = 1;
        else if (!win.minimized)
            appear.to(1);
    }

    function takePicture() {
        if (frame.width < 1 || !frame.visible)
            return;
        const k = Math.min(1, 320 / frame.width) * Screen.devicePixelRatio, id = win.windowId;
        frame.grabToImage(result => Stage.putPicture(id, result), Qt.size(Math.ceil(frame.width * k), Math.ceil(frame.height * k)));
    }

    Spring {
        id: appear
    }
    Spring {
        id: geometry
        value: 1
    }
    NumberAnimation {
        id: fade
        target: appear
        property: "value"
        to: 0
        duration: Theme.close
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Theme.easeInCubic
        onFinished: root.gone()
    }
    NumberAnimation {
        id: fly
        target: funnel
        property: "progress"
        duration: Theme.funnel
        onFinished: {
            Stage.setInFlight(root.tileKey, false);
            root.phase = root.win.minimized ? "minimized" : "normal";
        }
    }

    Connections {
        target: root.win

        function onModeAboutToChange() {
            root._from = root.shownRect; // what is on the screen, even mid-way
        }
        function onModeChanged() {
            geometry.value = 0;
            geometry.to(1);
        }
        function onDragged() {
            if (geometry.running)
                geometry.value = 1;
        }
        function onMinimizing() {
            fly.stop();
            appear.value = 1;
            root.phase = "capturing";
            Stage.setInFlight(root.tileKey, true);
            root.takePicture();
            funnel.progress = 0;
            snapshot.scheduleUpdate();
        }
        function onRestoring() {
            if (!root._hasSnapshot) {
                root.phase = "normal";
                appear.value = 0;
                appear.to(1);
                return;
            }
            // The tile goes at once, but the window grows out of where it was.
            root._frozenTile = Stage.dock?.tileRect(root.tileKey, root.win.appId) ?? Qt.rect(0, 0, 0, 0);
            root.phase = "restoring";
            Stage.setInFlight(root.tileKey, true);
            fly.stop();
            fly.duration = Theme.funnel * (Sora.slow() ? 8 : 1);
            fly.from = 1;
            fly.to = 0;
            fly.start();
        }
        function onClosed() {
            fly.stop();
            Stage.setInFlight(root.tileKey, false);
            if (root.phase === "minimized" || root.phase === "minimizing") {
                root.gone();
                return;
            }
            root.phase = "closing";
            fade.start();
        }
    }

    // The window itself. Shadow included, so it fades as one.
    Item {
        id: whole
        readonly property real room: 100

        readonly property rect at: root.settled ? Qt.rect(Math.round(root.win.rect.x), Math.round(root.win.rect.y), Math.round(root.win.rect.right) - Math.round(root.win.rect.x), Math.round(root.win.rect.bottom) - Math.round(root.win.rect.y))
                                                : Qt.rect(root.shownRect.x + root.slide + root.away.x * root.aside, root.shownRect.y + root.away.y * root.aside, root.shownRect.width, root.shownRect.height)
        x: at.x - room
        y: at.y - room
        width: at.width + room * 2
        height: at.height + room * 2
        visible: (root.phase === "normal" || root.phase === "capturing" || root.phase === "closing") && opacity > 0
        opacity: root.shown * root.dim
        layer.enabled: opacity < 1
        enabled: root.phase === "normal" && !root.spreading

        transform: [
            Scale {
                readonly property real k: root.shown >= 0.999 ? 1 : 0.94 + 0.06 * root.shown
                origin.x: whole.width / 2
                origin.y: whole.height / 2
                xScale: k
                yScale: k
            },
            Scale {
                // Spread: as a picture, its program is not asked for a new layout.
                readonly property real k: root.slot && whole.at.width > 0 ? 1 + (root.slot.width / whole.at.width - 1) * root.spread : 1
                origin.x: whole.room
                origin.y: whole.room
                xScale: k
                yScale: k
            },
            Translate {
                x: root.slot ? (root.slot.x - whole.at.x) * root.spread : 0
                y: root.slot ? (root.slot.y - whole.at.y) * root.spread : 0
            }
        ]

        Item {
            id: box
            anchors.fill: parent
            anchors.margins: whole.room

            GlassCover {
                anchors.fill: parent
                margin: 24
            }
            BoxShadow {
                visible: !root.win.fullscreen
                radius: Theme.windowRadius
                blurRadius: root.focused ? 48 : 24
                offsetY: root.focused ? 18 : 8
                color: Qt.rgba(0, 0, 0, root.focused ? 0.35 : 0.18)
            }
            Item {
                id: frame
                anchors.fill: parent
                readonly property real radius: root.win.fullscreen ? 0 : Theme.windowRadius
                // Klara Files has buttons and title in its sidebar and toolbar.
                readonly property bool files: root.win.appId === "files"
                readonly property bool skal: root.win.appId === "skal" // has a title of its own colour
                readonly property bool client: content.status === Loader.Ready && content.isClient

                Rectangle {
                    anchors.fill: parent
                    color: Theme.paper
                    radius: frame.radius
                    visible: !frame.client
                }
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.AllButtons
                    onPressed: Sora.shell.focusWindow(root.win.windowId)
                }
                DropStop {}
                TitleBar {
                    id: bar
                    z: 1
                    visible: !frame.files && !frame.skal
                    width: parent.width
                    height: Theme.titleBarHeight
                    topRadius: frame.radius
                    win: root.win
                    focused: root.focused
                    // A program in fullscreen has all of the screen. The bar comes
                    // down below the Pane when the pointer touches the top edge.
                    y: !frame.client || !root.win.fullscreen ? 0 : root.revealTitle ? Theme.paneHeight : -60
                    Behavior on y {
                        enabled: root.win.fullscreen && frame.client
                        NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOutCubic }
                    }
                    Rectangle {
                        y: parent.height
                        width: parent.width
                        height: 1
                        color: Theme.paper
                        Rectangle {
                            anchors.fill: parent
                            color: Theme.ink(20)
                        }
                    }
                }
                Loader {
                    id: content
                    readonly property bool isClient: Sora.surfaceOf(root.win.windowId) !== null
                    anchors.fill: parent
                    anchors.topMargin: frame.files || frame.skal || isClient && root.win.fullscreen ? 0 : Theme.titleBarHeight + 1
                    source: isClient ? "ClientSurface.qml" : ""
                    sourceComponent: isClient ? null : frame.files ? filesView : frame.skal ? skalView : placeholder
                    onLoaded: {
                        if (isClient) {
                            item.win = Qt.binding(() => root.win);
                            item.radius = Qt.binding(() => frame.radius);
                        }
                    }
                }
                Component {
                    id: filesView
                    FilesView { win: root.win; focused: root.focused }
                }
                Component {
                    id: skalView
                    SkalView { win: root.win; focused: root.focused; radius: frame.radius }
                }
                Component {
                    id: placeholder
                    WindowBody { win: root.win }
                }
            }
            ResizeGrips {
                anchors.fill: parent
                win: root.win
                visible: !root.win.fullscreen && !root.win.fixedSize
            }
        }
    }

    // The picture that flies into the Dock.
    ShaderEffectSource {
        id: snapshot
        sourceItem: frame
        live: false
        mipmap: true
        visible: false
        width: frame.width
        height: frame.height
        textureSize: Qt.size(Math.ceil(frame.width * Screen.devicePixelRatio), Math.ceil(frame.height * Screen.devicePixelRatio))
        onScheduledUpdateCompleted: {
            root._hasSnapshot = true;
            if (root.phase !== "capturing")
                return;
            root.phase = "minimizing";
            fly.duration = Theme.funnel * (Sora.slow() ? 8 : 1);
            fly.from = 0;
            fly.to = 1;
            fly.start();
        }
    }
    FunnelItem {
        id: funnel
        anchors.fill: parent
        // Already there while the picture is taken: without anybody to show it
        // to, none would be taken.
        visible: root.phase === "capturing" || root.phase === "minimizing" || root.phase === "restoring"
        source: snapshot
        from: root.win.rect
        to: visible ? root.phase === "restoring" ? root._frozenTile : Stage.dock?.tileRect(root.tileKey, root.win.appId) ?? Qt.rect(0, 0, 0, 0) : Qt.rect(0, 0, 0, 0)

        GlassCover {
            anchors.fill: parent
        }
    }
}
