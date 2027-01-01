import QtQuick

// The icon of a file; of a picture the picture itself.
Item {
    id: root

    required property var entry
    property real size: 56
    property bool thumbnail: true

    readonly property bool drawn: picture.status === Image.Ready

    implicitWidth: size
    implicitHeight: size

    AppIcon {
        visible: !root.drawn
        size: root.size
        iconName: root.entry.iconName
    }
    Item {
        readonly property bool vector: root.entry.name.toLowerCase().endsWith(".svg")
        visible: root.drawn
        anchors.centerIn: parent
        width: picture.paintedWidth
        height: picture.paintedHeight
        BoxShadow { visible: !parent.vector; blurRadius: 3; offsetY: 1; color: "#22000000" }
        Rectangle {
            visible: !parent.vector
            anchors.fill: parent
            anchors.margins: -0.5
            color: "#33000000"
        }
    }
    Image {
        id: picture
        readonly property int pixels: Math.max(16, Math.round(root.size * Screen.devicePixelRatio))
        anchors.fill: parent
        source: root.thumbnail && root.entry.isImage && root.entry.size <= 40e6 ? root.entry.picture : ""
        sourceSize: Qt.size(pixels, pixels)
        fillMode: Image.PreserveAspectFit
        autoTransform: true
        asynchronous: true
    }
}
