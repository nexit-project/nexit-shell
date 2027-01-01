import QtQuick
import QtQuick.Shapes

// The Klara mark: a four-pointed spark with a small companion.
Shape {
    id: root

    property real size: 16
    property color color: "#ffffff"
    readonly property real r: size / 2
    readonly property real k: r * 0.18

    width: size
    height: size
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
        fillColor: root.color
        strokeColor: "transparent"
        startX: root.r; startY: 0
        PathCubic { control1X: root.r + root.k * 0.4; control1Y: root.r - root.k; control2X: root.r + root.k; control2Y: root.r - root.k * 0.4; x: root.size; y: root.r }
        PathCubic { control1X: root.r + root.k; control1Y: root.r + root.k * 0.4; control2X: root.r + root.k * 0.4; control2Y: root.r + root.k; x: root.r; y: root.size }
        PathCubic { control1X: root.r - root.k * 0.4; control1Y: root.r + root.k; control2X: root.r - root.k; control2Y: root.r + root.k * 0.4; x: 0; y: root.r }
        PathCubic { control1X: root.r - root.k; control1Y: root.r - root.k * 0.4; control2X: root.r - root.k * 0.4; control2Y: root.r - root.k; x: root.r; y: 0 }
    }
    Rectangle {
        width: root.r * 0.26
        height: width
        radius: width / 2
        x: root.r * 1.72 - width / 2
        y: root.r * 0.28 - height / 2
        color: root.color
    }
}
