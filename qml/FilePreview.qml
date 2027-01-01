import QtQuick

// What is in a file, large: the picture, the beginning of a text, or else its
// icon. Another file fades in.
Item {
    id: root

    required property var entry
    property bool compact: false    // smaller text

    readonly property bool _text: entry.isText
    readonly property string _path: entry.path
    on_PathChanged: fade.restart()
    NumberAnimation { id: fade; target: content; property: "opacity"; from: 0; to: 1; duration: Theme.fast }

    Item {
        id: content
        anchors.fill: parent

        AppIcon {
            readonly property real want: Math.max(16, Math.min(256, Math.min(root.width, root.height) * 0.8))
            visible: root._text ? head.failed : picture.status !== Image.Ready
            anchors.centerIn: parent
            size: want
            renderSize: 256
            iconName: root.entry.iconName
        }
        Image {
            id: picture
            // Never larger than it is.
            readonly property size natural: root.entry.isImage ? Files.pictureSize(root._path) : Qt.size(0, 0)
            readonly property bool known: natural.width > 0 && natural.height > 0
            readonly property real shrink: known ? Math.min(1, root.width / natural.width, root.height / natural.height) : 1
            anchors.centerIn: parent
            width: known ? natural.width * shrink : root.width
            height: known ? natural.height * shrink : root.height
            visible: source.toString() !== ""
            source: root.entry.isImage && root.entry.size <= 80e6 ? root.entry.picture : ""
            // In steps, not for every pixel of a resize.
            readonly property int pixels: Math.max(128, Math.min(2400, Math.ceil(Math.max(width, height) * Screen.devicePixelRatio / 256) * 256))
            sourceSize: Qt.size(pixels, pixels)
            fillMode: Image.PreserveAspectFit
            autoTransform: true
            asynchronous: true
        }
        TextHead {
            id: head
            path: root._text ? root._path : ""
        }
        Rectangle {
            visible: root._text && !head.failed
            anchors.fill: parent
            radius: 8
            color: Theme.field
            border.width: 1
            border.color: Theme.ink(0x1a)
            Flickable {
                id: page
                anchors.fill: parent
                anchors.margins: root.compact ? 9 : 15
                clip: true
                interactive: false
                contentHeight: text.height
                Text {
                    id: text
                    width: page.width
                    text: head.text
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    font.family: Theme.mono
                    font.pointSize: Theme.pt(root.compact ? 9.5 : 12.5)
                    font.hintingPreference: Font.PreferNoHinting
                    lineHeightMode: Text.FixedHeight
                    lineHeight: (root.compact ? 9.5 : 12.5) * 1.35
                    color: Theme.ink(0xd9)
                }
            }
            Scroller { view: page }
        }
    }
}
