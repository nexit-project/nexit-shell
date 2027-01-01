import QtQuick

// The whole desktop, bottom to top: wallpaper, windows, app grid, Workspaces
// bar, Pane, Dock, switcher, panels, menus.
//
// When the top window is fullscreen, Pane and Dock slide away and come back
// while the pointer touches the edge of the screen.
Item {
    id: root

    readonly property var shell: Sora.shell
    readonly property real dockReserve: 8 * 2 + 54 + 6 * 2
    readonly property bool fullscreen: shell.fullscreenWindowId >= 0
    readonly property bool overview: shell.spreadActive && shell.spreadAppId === ""
    property bool revealPane: false
    property bool revealDock: false
    onFullscreenChanged: revealPane = revealDock = false

    function report() {
        if (width > 0 && height > 0)
            shell.setScreen(Qt.size(width, height), Qt.rect(0, Theme.paneHeight, width, height - Theme.paneHeight - dockReserve));
    }
    onWidthChanged: report()
    onHeightChanged: report()
    Component.onCompleted: {
        Stage.scene = scene;
        Stage.desktop = desktop;
        Stage.softWallpaper = soft;
        Stage.clearWallpaper = sharp;
        Stage.dock = dock;
        Stage.menus = menus;
        Stage.carrier = carrier;
        report();
    }

    // Slides a bar out of the screen and back.
    component Slide: NumberAnimation {
        property bool shown
        duration: Theme.medium
        easing.type: Easing.BezierSpline
        easing.bezierCurve: shown ? Theme.easeOutBack : Theme.easeInCubic
    }

    Image { id: soft; visible: false; width: root.width; height: root.height; source: Sora.wallpaper(Sora.picture, "blur24", width, height, Screen.devicePixelRatio) }
    Image { id: sharp; visible: false; width: root.width; height: root.height; source: Sora.wallpaper(Sora.picture, "blur5", width, height, Screen.devicePixelRatio) }

    Item {
        id: desktop
        anchors.fill: parent

        Item {
            id: scene
            anchors.fill: parent

            Image {
                anchors.fill: parent
                source: Sora.wallpaper(Sora.picture, "main", root.width, root.height, Screen.devicePixelRatio)
            }
            DesktopIcons {
                anchors.fill: parent
                free: Qt.rect(8, Theme.paneHeight + 14, width - 16, height - Theme.paneHeight - 6 - root.dockReserve - 4 - 16)
            }
            WindowLayer {
                id: windowLayer
                anchors.fill: parent
                revealTitle: root.revealPane
                spreadArea: {
                    const top = Theme.paneHeight + (root.shell.spreadAppId === "" ? 92 + 64 : 36);
                    return Qt.rect(56, top, root.width - 112, root.height - top - root.dockReserve - 40);
                }
            }
            AppGrid {
                anchors.fill: parent
                bottomInset: root.dockReserve
            }
        }
        FilesPreview {
            anchors.fill: parent
            visible: !root.shell.appGridOpen
        }
        FileChooserLayer {
            anchors.fill: parent
        }
        FilesPanels {
            anchors.fill: parent
        }
        SpreadTiles {
            anchors.fill: parent
            windows: windowLayer
        }
        WorkspacesBar {
            id: spaces
            anchors.horizontalCenter: parent.horizontalCenter
            y: Theme.paneHeight + 18 + (root.overview ? 0 : -1.6 * height)
            opacity: root.overview ? 1 : 0
            visible: opacity > 0
            enabled: root.overview
            Behavior on y { Slide { shown: root.overview } }
            Behavior on opacity { NumberAnimation { duration: Theme.medium } }
        }

        Pane {
            id: pane
            readonly property bool shown: !root.shell.appGridOpen && (!root.fullscreen || root.revealPane)
            width: parent.width
            y: shown ? 0 : -1.2 * height
            enabled: shown
            solid: root.fullscreen
            Behavior on y { Slide { shown: pane.shown } }
        }
        Dock {
            id: dock
            readonly property bool shown: root.shell.appGridOpen || !root.fullscreen || root.revealDock
            width: parent.width
            y: parent.height - (shown ? height : 0)
            enabled: shown
            Behavior on y { enabled: dock.ready; Slide { shown: dock.shown } }
            property bool ready: false
            Timer { running: true; interval: 100; onTriggered: dock.ready = true }
        }
        Item {
            // Above everything: a program keeps the hovering over it to itself.
            anchors.fill: parent
            PointHandler {
                acceptedButtons: Qt.AllButtons
                onActiveChanged: if (active && !Files.dialog.number) Stage.leaveField(point.scenePosition)
            }
            HoverHandler {
                // Both bars stay while the pointer is on either.
                enabled: root.fullscreen
                onPointChanged: {
                    const y = point.position.y;
                    const bar = Sora.surfaceOf(root.shell.fullscreenWindowId) ? 53 : 0;
                    root.revealPane = hovered && (y < 3 || root.revealPane && y < Theme.paneHeight + bar);
                    root.revealDock = hovered && (y >= root.height - 3 || root.revealDock && y >= root.height - root.dockReserve);
                }
            }
        }
    }
    FilesCarrier {
        id: carrier
        anchors.fill: parent
    }
    WindowSwitcherLayer {
        anchors.fill: parent
    }
    ShellPanels {
        anchors.fill: parent
    }
    GlassMenus {
        id: menus
        anchors.fill: parent
    }
    SessionLayer {
        anchors.fill: parent
    }
}
