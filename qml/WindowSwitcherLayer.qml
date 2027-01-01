import QtQuick

// Alt+Tab: the row of windows in the middle of the screen.
Item {
    id: root

    readonly property var switcher: Sora.switcher
    readonly property real tile: 124
    readonly property int perRow: Math.max(1, Math.min(9, Math.floor((width - 120) / tile)))

    visible: switcher.visible

    MouseArea {
        anchors.fill: parent
        onClicked: root.switcher.cancel()
    }
    Item {
        anchors.centerIn: parent
        width: flow.width + 28
        height: flow.height + 28
        scale: Math.min(1, (root.width - 80) / width, (root.height - 80) / height)

        GlassSurface {
            anchors.fill: parent
            radius: 24
            behind: Stage.desktop
        }
        MouseArea {
            anchors.fill: parent
        }
        Column {
            id: flow
            x: 14
            y: 14
            width: Math.min(root.perRow, root.switcher.windows.length) * root.tile
            Repeater {
                model: Math.ceil(root.switcher.windows.length / root.perRow)
                Row {
                    id: line
                    required property int index
                    anchors.horizontalCenter: parent.horizontalCenter
                    Repeater {
                        model: root.switcher.windows.slice(line.index * root.perRow, (line.index + 1) * root.perRow)
                        Rectangle {
                            id: item
                            required property var modelData
                            readonly property bool chosen: modelData.id === root.switcher.selected
                            width: root.tile
                            height: 14 + 64 + 8 + title.implicitHeight + 10
                            radius: 14
                            color: chosen ? Qt.alpha(Theme.accent, 0.3) : "transparent"
                            AppIcon {
                                x: (parent.width - width) / 2
                                y: 14
                                size: 64
                                iconName: item.modelData.iconName
                                opacity: item.modelData.minimized ? 0.5 : 1
                            }
                            KText {
                                id: title
                                x: 8
                                y: 86
                                width: parent.width - 16
                                horizontalAlignment: Text.AlignHCenter
                                text: item.modelData.title
                                size: 12.5
                                weight: item.chosen ? Font.DemiBold : Font.Normal
                                elide: Text.ElideRight
                            }
                            MouseArea {
                                // Only when the pointer moves, not when the row
                                // appears below it.
                                property point was: Qt.point(-1, -1)
                                anchors.fill: parent
                                hoverEnabled: true
                                onPositionChanged: mouse => {
                                    const at = mapToItem(null, mouse.x, mouse.y);
                                    if (was.x >= 0 && (was.x !== at.x || was.y !== at.y))
                                        root.switcher.select(item.modelData.id);
                                    was = at;
                                }
                                onClicked: {
                                    root.switcher.select(item.modelData.id);
                                    root.switcher.commit();
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
