import QtQuick

// Stands for the contents of a program that does not run yet.
Item {
    id: root

    required property TrackedWindow win
    readonly property string mode: win.fullscreen ? "fullscreen" : win.zoomed ? "zoomed" : win.snapName || "window"

    clip: true
    Column {
        anchors.centerIn: parent
        AppIcon {
            anchors.horizontalCenter: parent.horizontalCenter
            iconName: root.win.iconName
            size: 72
        }
        Item { width: 1; height: 12 }
        KText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.win.appName
            size: 15
            weight: Font.DemiBold
        }
        Item { width: 1; height: 4 }
        KText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Math.round(root.win.rect.width) + " × " + Math.round(root.win.rect.height) + "  ·  " + root.mode
            size: 12
            color: Theme.ink(0x80)
        }
    }
}
