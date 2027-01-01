import QtQuick

// Contents of a window of Klara Files: sidebar, toolbar, the files and the path.
Item {
    id: root

    required property TrackedWindow win
    required property bool focused
    property FilesWindow files: Files.windowFor(win.windowId)
    readonly property bool active: focused && !Files.desktopActive

    Component.onDestruction: {
        const id = win.windowId;
        files = null;
        Files.release(id);
    }

    Item {
        // The sidebar slides out to the left.
        id: side
        width: root.files.sidebar ? 196 : 0
        height: parent.height
        clip: width < 196
        Behavior on width { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOutCubic } }
        FilesSidebar {
            x: 8
            y: 8
            width: 180
            height: parent.height - 16
            visible: side.width > 0
            win: root.win
            files: root.files
            focused: root.focused
        }
    }
    Item {
        id: main
        anchors.left: side.right
        anchors.right: parent.right
        height: parent.height

        FilesToolbar {
            id: tools
            width: parent.width
            win: root.win
            files: root.files
            focused: root.focused
        }
        Rectangle {
            id: line
            anchors.top: tools.bottom
            width: parent.width
            height: 1
            color: Theme.ink(0x14)
        }
        Item {
            id: room
            anchors.top: line.bottom
            anchors.bottom: path.top
            width: parent.width
            clip: true

            readonly property bool empty: root.files.entries.count === 0 && (root.files.view !== FilesWindow.Columns || root.files.query !== "")

            FilesDrop {
                id: drop
                anchors.fill: parent
                enabled: root.files.query === "" && root.files.view !== FilesWindow.Columns
                dir: root.files.path
            }
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onPressed: mouse => {
                    root.files.clearSelection();
                    if (mouse.button === Qt.RightButton && root.files.query === "")
                        Stage.openFilesMenu(root.files, true, mapToItem(null, mouse.x, mouse.y));
                }
            }
            KText {
                anchors.centerIn: parent
                visible: room.empty
                size: 13
                color: Theme.ink(0x66)
                text: root.files.query !== "" ? root.files.searching ? "Searching…" : "No Results"
                    : root.files.loading ? "Loading…" : root.files.path === Files.trash ? "Trash is empty" : "This folder is empty"
            }
            Loader {
                anchors.fill: parent
                active: !room.empty
                // What is found may come from everywhere: no columns then.
                sourceComponent: root.files.view === FilesWindow.Icons ? icons
                    : root.files.view === FilesWindow.Gallery ? gallery
                    : root.files.view === FilesWindow.Columns && root.files.query === "" ? columns : list
            }
            Rectangle {
                anchors.fill: parent
                visible: drop.over
                color: "transparent"
                border.width: 3
                border.color: "#990a84ff"
            }
        }
        FilesPathBar {
            id: path
            anchors.bottom: parent.bottom
            width: parent.width
            files: root.files
        }
    }
    Component { id: icons; FilesIcons { files: root.files; focused: root.active } }
    Component { id: list; FilesList { files: root.files; focused: root.active } }
    Component { id: columns; FilesColumns { files: root.files; focused: root.active } }
    Component { id: gallery; FilesGallery { files: root.files; focused: root.active } }

    Item {
        // Above everything: sees each press, whoever takes it.
        anchors.fill: parent
        PointHandler {
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onActiveChanged: if (active) Sora.shell.focusWindow(root.win.windowId)
        }
    }
}
