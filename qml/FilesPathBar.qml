import QtQuick

// Where we are, as folders to go to or to drop into; how many files, and how
// much room there is.
Item {
    id: root

    required property FilesWindow files

    height: 26
    Rectangle {
        width: parent.width
        height: 1
        color: Theme.ink(0x14)
    }
    Item {
        x: 10
        width: status.x - 12 - x
        height: parent.height
        clip: true
        Row {
            // At the right; the end stays in view.
            x: parent.width - width
            y: 1
            height: 25
            Repeater {
                model: root.files.crumbs
                Row {
                    id: crumb
                    required property var modelData
                    required property int index
                    height: 25
                    Item {
                        visible: crumb.index > 0
                        width: 14
                        height: 25
                        Glyph { anchors.centerIn: parent; name: "chevron"; size: 10 }
                    }
                    Rectangle {
                        width: name.x + name.width
                        height: 16
                        anchors.verticalCenter: parent.verticalCenter
                        color: drop.over ? "#330a84ff" : "transparent"
                        AppIcon { anchors.verticalCenter: parent.verticalCenter; size: 13; iconName: crumb.modelData.icon }
                        KText {
                            id: name
                            x: 16
                            anchors.verticalCenter: parent.verticalCenter
                            text: crumb.modelData.title
                            size: 11.5
                            color: Theme.ink(0x99)
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: root.files.go(crumb.modelData.path)
                        }
                        FilesDrop { id: drop; anchors.fill: parent; dir: crumb.modelData.path }
                    }
                }
            }
        }
    }
    KText {
        id: status
        anchors.right: parent.right
        anchors.rightMargin: 10
        y: 1 + (25 - height) / 2
        text: root.files.status
        size: 11.5
        color: Theme.ink(0x99)
    }
}
