import QtQuick

// Over the windows of a Spread: ring and title on hover, a click picks one, in
// Overview it can be dragged onto a Workspace.
Item {
    id: root

    required property WindowLayer windows

    Repeater {
        model: root.windows.spreading ? root.windows.spreadIds : []
        Item {
            id: tile
            required property int modelData
            readonly property var slot: root.windows.targets[modelData]
            readonly property var info: Sora.windowInfo(modelData)

            visible: !!slot && !!info.rect
            x: visible ? info.rect.x + (slot.x - info.rect.x) * root.windows.spread : 0
            y: visible ? info.rect.y + (slot.y - info.rect.y) * root.windows.spread : 0
            width: visible ? info.rect.width + (slot.width - info.rect.width) * root.windows.spread : 0
            height: visible ? info.rect.height + (slot.height - info.rect.height) * root.windows.spread : 0
            enabled: Sora.shell.spreadActive
            z: mouse.containsMouse ? 1 : 0

            Rectangle {
                anchors.fill: parent
                radius: 12
                color: "transparent"
                border.width: 3
                border.color: mouse.containsMouse ? Theme.accent : "transparent"
            }
            MouseArea {
                id: mouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                drag.target: chip
                drag.threshold: 2
                onPressed: event => {
                    chip.x = event.x;
                    chip.y = event.y;
                }
                onReleased: {
                    if (drag.active)
                        chip.Drag.drop();
                }
                onClicked: Sora.shell.focusWindow(tile.modelData)
            }
            Item {
                anchors.horizontalCenter: parent.horizontalCenter
                y: parent.height + 34 - height
                width: Math.min(title.implicitWidth, tile.width + 80 - 20) + 20
                height: title.implicitHeight + 8
                opacity: mouse.containsMouse ? 1 : 0
                visible: opacity > 0
                Behavior on opacity { NumberAnimation { duration: Theme.fast } }
                GlassSurface {
                    anchors.fill: parent
                    radius: 9
                }
                KText {
                    id: title
                    x: 10
                    y: 4
                    width: parent.width - 20
                    text: tile.info.title ?? ""
                    size: 12.5
                    weight: Font.DemiBold
                    elide: Text.ElideRight
                }
            }
            // Follows the pointer while it is dragged.
            Item {
                id: chip
                width: name.implicitWidth + 24
                height: name.implicitHeight + 16
                opacity: 0.85
                visible: mouse.drag.active
                Drag.active: mouse.drag.active
                Drag.keys: ["window"]
                Drag.source: chip
                property int windowId: tile.modelData
                GlassSurface {
                    anchors.fill: parent
                    radius: 10
                }
                KText {
                    id: name
                    x: 12
                    y: 8
                    text: tile.info.title ?? ""
                    weight: Font.DemiBold
                }
            }
        }
    }
}
