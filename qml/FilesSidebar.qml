import QtQuick

GlassSurface {
    id: root

    required property TrackedWindow win
    required property FilesWindow files
    required property bool focused

    radius: 8
    elevation: 0
    tint: Theme.sidebar
    paper: Theme.paper
    paperRect: {
        // Where the window ends at the edge of the screen nothing else shines in.
        const s = sceneRect, far = 1000;
        return Qt.rect(s.x <= 8 ? -far : -8, s.y <= 8 ? -far : -8,
                       (s.x <= 8 ? far : 8) + (s.x - 8 + win.rect.width >= (Stage.scene?.width ?? 0) ? far : win.rect.width),
                       (s.y <= 8 ? far : 8) + (s.bottom + 8 >= (Stage.scene?.height ?? 0) ? far : height + 8));
    }

    WindowDragArea {
        width: parent.width
        height: 40
        win: root.win
    }
    WindowButtons {
        x: 12
        y: (40 - height) / 2
        win: root.win
        focused: root.focused
    }
    Flickable {
        id: view
        anchors.fill: parent
        anchors.topMargin: 40
        clip: true
        interactive: false
        contentHeight: all.height

        Column {
            id: all
            width: view.width
            Repeater {
                model: Files.sidebar
                Column {
                    id: section
                    required property var modelData
                    required property int index
                    width: all.width
                    Item { width: 1; height: section.index ? 12 : 6 }
                    KText {
                        x: 16
                        text: section.modelData.title
                        size: 11
                        weight: Font.DemiBold
                        color: Theme.ink(0x66)
                    }
                    Item { width: 1; height: 4 }
                    Repeater {
                        model: section.modelData.items
                        Item {
                            id: row
                            required property var modelData
                            width: section.width
                            height: 30
                            Rectangle {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                anchors.topMargin: 1
                                anchors.bottomMargin: 1
                                radius: 8
                                color: drop.over ? "#330a84ff" : root.files.path === row.modelData.path && root.files.query === "" ? Theme.ink(0x1f) : mouse.containsMouse ? Theme.ink(0x0d) : "transparent"
                                border.width: drop.over ? 1.5 : 0
                                border.pixelAligned: false
                                border.color: Theme.accent
                                AppIcon { x: 8; y: 6; size: 16; iconName: row.modelData.icon }
                                KText {
                                    x: 32
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 40
                                    elide: Text.ElideRight
                                    text: row.modelData.title
                                    size: 13
                                }
                                MouseArea {
                                    id: mouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: root.files.go(row.modelData.path)
                                }
                                FilesDrop { id: drop; anchors.fill: parent; dir: row.modelData.path }
                            }
                        }
                    }
                }
            }
        }
    }
    Scroller { view: view }
}
