import QtQuick

// The shadow of a box that fills the parent.
ShaderEffect {
    property real blurRadius: 24
    property real offsetY: 0
    property real radius: 0
    property color color: "#40000000"

    readonly property real sigma: blurRadius * 0.57735 + 0.5
    readonly property real margin: Math.ceil(sigma * 3)
    readonly property size size: Qt.size(width, height)

    x: -margin
    y: -margin + offsetY
    width: (parent?.width ?? 0) + margin * 2
    height: (parent?.height ?? 0) + margin * 2
    fragmentShader: "qrc:/shaders/shadow.frag.qsb"
}
