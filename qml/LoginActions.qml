import QtQuick
import QtQuick.Shapes

// Sleep, Restart and Shut Down below a login.
Row {
    id: root

    property var actions: [] // sleep, restart, shutdown
    signal chosen(string action)

    readonly property var _signs: ({
        sleep: ["", "M.495 .26 A.24 .24 0 1 0 .706 .623 A.216 .216 0 0 1 .495 .26 Z"],
        restart: ["M.609 .286 A.24 .24 0 1 1 .361 .303 M.609 .286 L.479 .256 M.609 .286 L.599 .416", ""],
        shutdown: ["M.64 .305 A.24 .24 0 1 1 .36 .305 M.5 .212 V.464", ""]
    })
    spacing: 36
    Repeater {
        model: root.actions
        Column {
            id: one
            required property string modelData
            spacing: 5
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 26
                height: 26
                radius: 13
                color: press.pressed ? "#66ffffff" : "#40ffffff"
                Shape {
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        scale: Qt.size(26, 26)
                        strokeColor: "#ffffff"
                        strokeWidth: 26 / 15
                        fillColor: "transparent"
                        capStyle: ShapePath.RoundCap
                        PathSvg { path: root._signs[one.modelData][0] }
                    }
                    ShapePath {
                        scale: Qt.size(26, 26)
                        strokeWidth: -1
                        fillColor: "#ffffff"
                        PathSvg { path: root._signs[one.modelData][1] }
                    }
                }
                MouseArea { id: press; anchors.fill: parent; anchors.margins: -10; anchors.bottomMargin: -24; onClicked: root.chosen(one.modelData) }
            }
            KText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: ({sleep: "Sleep", restart: "Restart", shutdown: "Shut Down"})[one.modelData]
                size: 11.5
                weight: Font.Medium
                color: "#ffffff"
                shadow: true
            }
        }
    }
}
