import QtQuick

// A minimized window: its picture with the icon of the app in the corner.
Item {
    id: root

    property int windowId
    property string iconName
    property real size
    readonly property string picture: Stage.pictures[windowId]?.url ?? ""

    Item {
        readonly property real room: root.size * 0.92
        readonly property real ratio: shot.implicitHeight > 0 ? shot.implicitWidth / shot.implicitHeight : 1
        visible: root.picture !== ""
        anchors.centerIn: parent
        width: ratio >= 1 ? room : room * ratio
        height: ratio >= 1 ? room / ratio : room
        BoxShadow { radius: root.size * 0.05; blurRadius: 4; offsetY: 1; color: "#33000000" }
        Image {
            id: shot
            anchors.fill: parent
            source: root.picture
            mipmap: true
            layer.enabled: true
            layer.textureSize: Qt.size(Math.ceil(width * 2), Math.ceil(height * 2))
            layer.smooth: true
            layer.effect: ShaderEffect {
                property real radius: root.size * 0.05
                property size size: Qt.size(width, height)
                fragmentShader: "qrc:/shaders/roundclip.frag.qsb"
            }
        }
    }
    // Minimized before anybody saw it.
    Rectangle {
        visible: root.picture === ""
        x: root.size * 0.04
        y: root.size * 0.14
        width: root.size * 0.92
        height: root.size * 0.72
        radius: root.size * 0.12
        color: "#f7f7f9"
        Row {
            x: root.size * 0.06
            y: root.size * 0.06
            spacing: root.size * 0.03
            Repeater {
                model: ["#ff5f57", "#febc2e", "#28c840"]
                Rectangle {
                    required property color modelData
                    width: root.size * 0.07
                    height: width
                    radius: width / 2
                    color: modelData
                }
            }
        }
    }
    AppIcon {
        x: root.size * 1.02 - width
        y: root.size - height
        size: root.size * 0.42
        renderSize: 40
        iconName: root.iconName
    }
}
