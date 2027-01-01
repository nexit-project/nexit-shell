import QtQuick

// A sign that can be clicked, in a toolbar.
Rectangle {
    id: tool
    property string glyph
    property bool usable: true
    property bool chosen: false
    signal tapped()

    width: 30
    height: 28
    radius: 7
    color: chosen ? Theme.ink(0x1f) : mouse.containsMouse && usable ? Theme.ink(0x0f) : "transparent"
    Glyph {
        anchors.centerIn: parent
        name: tool.glyph
        size: 15
        color: Theme.ink(tool.usable ? 0xb3 : 0x33)
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        onClicked: if (tool.usable) tool.tapped()
    }
}
