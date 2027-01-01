import QtQuick

Item {
    property alias text: label.text
    width: label.implicitWidth + 22
    height: label.implicitHeight + 8
    GlassSurface {
        anchors.fill: parent
        radius: 9
        elevation: 0.5
    }
    KText {
        id: label
        x: 11
        y: 4
        size: 13
        color: Theme.glassText
    }
}
