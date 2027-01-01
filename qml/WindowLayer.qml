import QtQuick

// All windows. Their place follows from the shell; here they slide with the
// Workspaces and spread out for Spread and Overview.
Item {
    id: root

    property bool revealTitle: false
    property rect spreadArea        // room for Spread on the primary screen

    readonly property var shell: Sora.shell
    readonly property real spread: spreadSpring.value
    readonly property bool spreading: spread > 0.001 && spreadIds.length > 0
    property var spreadIds: []
    readonly property var targets: {
        shell.focusedWindowId; shell.currentWorkspace; windowsChanged; // what it depends on
        return spreading ? windows.spreadTargets(spreadIds, spreadArea) : ({});
    }
    property int windowsChanged: 0
    property int _workspace: 0
    property bool _spread: false

    signal picturesWanted(var ids)

    function _picturesOf(workspace: int) {
        picturesWanted(shell.windowsOf(workspace).map(w => w.id));
    }

    function _sync() {
        ++windowsChanged;
        if (shell.currentWorkspace !== _workspace) {
            const from = _workspace;
            _workspace = shell.currentWorkspace;
            _picturesOf(from);
            workspaceSpring.to(_workspace);
        }
        if (shell.spreadActive) {
            spreadIds = windows.spreadIds(shell.spreadAppId);
            if (!_spread) {
                _spread = true;
                spreadSpring.to(1);
                if (shell.spreadAppId === "")
                    picturesWanted(spreadIds);
            }
        } else if (_spread) {
            _spread = false;
            spreadSpring.to(0);
        }
    }

    Component.onCompleted: {
        _workspace = shell.currentWorkspace;
        workspaceSpring.value = _workspace;
    }
    Connections {
        target: root.shell
        function onChanged() { root._sync(); }
    }
    WindowModel {
        id: windows
        shell: Sora.shell
    }
    Spring {
        id: workspaceSpring
        stiffness: 260
        damping: 0.92
    }
    Spring {
        id: spreadSpring
        stiffness: 300
        damping: 0.82
        onSettled: {
            if (!root._spread)
                root.spreadIds = [];
        }
    }

    Spring {
        id: asideSpring
        stiffness: 260
        damping: 0.92
    }
    Connections {
        target: Sora
        function onDesktopShownChanged() { asideSpring.to(Sora.desktopShown ? 1 : 0); }
    }

    // Spread: the desktop steps back; a click on it ends the Spread.
    Item {
        anchors.fill: parent
        visible: root.spreading
        readonly property real k: Math.max(0, Math.min(1, root.spread))

        GlassCover {
            anchors.fill: parent
        }
        Image {
            anchors.fill: parent
            opacity: parent.k
            source: parent.visible ? Sora.wallpaper(Sora.picture, "blur14", root.width, root.height, Screen.devicePixelRatio) : ""
        }
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.28 * parent.k)
        }
        MouseArea {
            anchors.fill: parent
            enabled: root.shell.spreadActive
            onClicked: root.shell.dismissSpread()
        }
    }

    Repeater {
        id: frames
        model: windows
        WindowFrame {
            id: frame
            anchors.fill: parent
            // Windows of other Workspaces exist only while they slide past.
            slide: (win.workspace - workspaceSpring.value) * root.width
            visible: Math.abs(slide) < root.width
            focused: root.shell.focusedWindowId === win.windowId && !root.shell.desktopActive
            revealTitle: root.revealTitle
            spreading: root.spreading
            spread: root.spread
            aside: asideSpring.value
            slot: root.targets[win.windowId]
            onGone: {
                Stage.dropPicture(win.windowId);
                windows.release(win.windowId);
            }
            Connections {
                target: root
                function onPicturesWanted(ids) {
                    if (ids.includes(frame.win.windowId))
                        frame.takePicture();
                }
            }
        }
    }

    // Where the dragged window will go; it lies right below that window.
    Rectangle {
        id: snap
        property var wanted: root.shell.snapPreview
        property rect place
        property bool moving: false
        onWantedChanged: {
            if (!wanted) {
                visible = false;
                return;
            }
            moving = visible; // it appears in its place and moves from there
            place = Qt.rect(wanted.rect.x + 6, wanted.rect.y + 6, wanted.rect.width - 12, wanted.rect.height - 12);
            if (visible)
                return;
            visible = true;
            show.restart();
        }
        readonly property int below: {
            root.windowsChanged;
            for (let i = 0; i < frames.count; ++i)
                if (wanted && frames.itemAt(i)?.win.windowId === wanted.windowId)
                    return frames.itemAt(i).win.z;
            return 0;
        }
        property real k: 0
        visible: false
        z: below - 0.5
        x: place.x
        y: place.y
        width: place.width
        height: place.height
        radius: Theme.windowRadius
        color: Qt.alpha(Theme.accent, 0.22 * k)
        border.width: 2
        border.color: Qt.alpha(Theme.accent, 0.7 * k)
        NumberAnimation on k { id: show; from: 0; to: 1; duration: Theme.medium; running: false }

        component Glide: NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOutCubic }
        Behavior on x { enabled: snap.moving; Glide {} }
        Behavior on y { enabled: snap.moving; Glide {} }
        Behavior on width { enabled: snap.moving; Glide {} }
        Behavior on height { enabled: snap.moving; Glide {} }
        GlassCover {
            anchors.fill: parent
        }
    }
}
