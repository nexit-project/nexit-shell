import QtQuick
import QtQuick.Shapes

Shape {
    id: root

    property color color: "#ffffff"
    width: 14
    height: 14
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
        strokeColor: root.color
        strokeWidth: 2
        fillColor: "transparent"
        capStyle: ShapePath.RoundCap
        PathAngleArc { centerX: 7; centerY: 7; radiusX: 6; radiusY: 6; startAngle: 0; sweepAngle: 252 }
    }
    RotationAnimator on rotation { from: 0; to: 360; duration: 900; loops: Animation.Infinite; running: visible }
}
