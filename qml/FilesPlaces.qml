import QtQuick

// The places and disks a window can go to.
Item {
    id: root

    required property FilesWindow files
    property var sections: Files.sidebar

    Flickable {
        id: view
        anchors.fill: parent
        clip: true
        interactive: false
        contentHeight: all.height

        Column {
            id: all
            width: view.width
            Repeater {
                model: root.sections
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
                            readonly property bool mounted: modelData.path !== ""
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
                                AppIcon { x: 8; y: 6; size: 16; iconName: row.modelData.icon; opacity: row.mounted ? 1 : 0.5 }
                                KText {
                                    x: 32
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 40 - (eject.visible ? 20 : 0)
                                    elide: Text.ElideRight
                                    text: row.modelData.title
                                    size: 13
                                    color: Theme.ink(row.mounted ? 0xe0 : 0x80)
                                }
                                MouseArea {
                                    id: mouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: {
                                        if (row.mounted)
                                            root.files.go(row.modelData.path);
                                        else
                                            Files.openVolume(row.modelData.device, root.files);
                                    }
                                }
                                FilesDrop { id: drop; anchors.fill: parent; enabled: row.mounted && !root.files.choosing; dir: row.modelData.path }
                                MouseArea {
                                    id: eject
                                    visible: row.mounted && !!row.modelData.ejects && !root.files.choosing
                                    anchors.right: parent.right
                                    anchors.rightMargin: 6
                                    width: 20
                                    height: parent.height
                                    onClicked: Files.eject(row.modelData.device)
                                    Glyph { anchors.centerIn: parent; name: "eject"; size: 12 }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    Scroller { view: view }
}
