import QtQuick

// At the top of Overview: one miniature per Workspace (click: go there, drop a
// window: move it there, ×: remove) and a + button.
Row {
    id: root

    readonly property var shell: Sora.shell
    readonly property real thumbHeight: 92
    readonly property rect screen: shell.primaryScreen
    readonly property real thumbWidth: screen.height > 0 ? thumbHeight * screen.width / screen.height : thumbHeight

    height: thumbHeight + 34

    Repeater {
        model: root.shell.workspaceCount
        Item {
            id: space
            required property int index
            readonly property bool current: root.shell.currentWorkspace === index
            readonly property bool dropping: drop.containsDrag && Sora.windowInfo(drop.drag.source?.windowId ?? -1).workspace !== index
            readonly property real k: root.thumbWidth / Math.max(1, root.screen.width)
            width: root.thumbWidth + 20
            height: root.height

            HoverHandler {
                id: hover
                cursorShape: Qt.PointingHandCursor
            }
            TapHandler {
                onTapped: root.shell.switchWorkspace(space.index)
            }
            Item {
                id: thumb
                x: 10
                y: (root.height - height - 8 - label.height) / 2
                width: root.thumbWidth
                height: root.thumbHeight

                BoxShadow { radius: 8; blurRadius: 12; offsetY: 4; color: "#40000000" }
                Item {
                    id: inside
                    anchors.fill: parent
                    anchors.margins: ring.border.width
                    layer.enabled: true
                    layer.smooth: true
                    layer.textureSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(height * Screen.devicePixelRatio))
                    layer.effect: ShaderEffect {
                        property real radius: 8 - ring.border.width
                        property size size: Qt.size(width, height)
                        fragmentShader: "qrc:/shaders/roundclip.frag.qsb"
                    }
                    Image {
                        anchors.fill: parent
                        source: Sora.wallpaper(Sora.picture, "blur0", root.screen.width, root.screen.height, Screen.devicePixelRatio)
                    }
                    Repeater {
                        model: {
                            root.shell.focusedWindowId; root.shell.currentWorkspace; Sora.revision;
                            return root.shell.windowsOf(space.index);
                        }
                        Item {
                            required property var modelData
                            x: (modelData.rect.x - root.screen.x) * space.k
                            y: (modelData.rect.y - root.screen.y) * space.k
                            width: modelData.rect.width * space.k
                            height: modelData.rect.height * space.k
                            BoxShadow { radius: 2; blurRadius: 3; color: "#33000000" }
                            Rectangle {
                                anchors.fill: parent
                                radius: 2
                                color: "#f2fbfbfd"
                            }
                            Image {
                                anchors.fill: parent
                                source: Stage.pictures[parent.modelData.id]?.url ?? ""
                                mipmap: true
                            }
                        }
                    }
                }
                Rectangle {
                    id: ring
                    anchors.fill: parent
                    radius: 8
                    color: "transparent"
                    border.pixelAligned: false
                    border.width: space.dropping || space.current ? 2.5 : 1
                    border.color: space.dropping ? Theme.accent : space.current ? "#ffffff" : "#55ffffff"
                    Behavior on border.width { NumberAnimation { duration: Theme.fast } }
                    Behavior on border.color { ColorAnimation { duration: Theme.fast } }
                }
                DropArea {
                    id: drop
                    anchors.fill: parent
                    keys: ["window"]
                    onDropped: event => root.shell.moveWindowToWorkspace(event.source.windowId, space.index)
                }
                Rectangle {
                    x: -8
                    y: -8
                    width: 20
                    height: 20
                    radius: 10
                    visible: hover.hovered && root.shell.workspaceCount > 1
                    color: "#ee3a3a3c"
                    border.width: 0.5
                    border.pixelAligned: false
                    border.color: "#66ffffff"
                    KText { anchors.centerIn: parent; text: "×"; size: 14; lineHeight: 14; color: "#ffffff" }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.shell.removeWorkspace(space.index)
                    }
                }
            }
            KText {
                id: label
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: thumb.bottom
                anchors.topMargin: 8
                text: "Desktop " + (space.index + 1)
                size: 12
                weight: space.current ? Font.DemiBold : Font.Medium
                color: "#ffffff"
                shadow: true
            }
        }
    }
    Item { width: 6; height: 1 }
    Rectangle {
        y: (root.height - 70) / 2
        width: 44
        height: 44
        radius: 22
        color: plus.containsMouse ? "#55ffffff" : "#33ffffff"
        border.width: 0.5
        border.pixelAligned: false
        border.color: "#66ffffff"
        Behavior on color { ColorAnimation { duration: Theme.fast } }
        KText { anchors.centerIn: parent; text: "+"; size: 24; lineHeight: 24; color: "#ffffff" }
        MouseArea {
            id: plus
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            enabled: root.shell.workspaceCount < 16
            onClicked: root.shell.addWorkspace()
        }
    }
}
