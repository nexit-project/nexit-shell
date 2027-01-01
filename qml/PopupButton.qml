import QtQuick

// Shows the chosen one of `options` ({id, label}); a click shows them all.
Rectangle {
    id: root

    property var options: []
    property string value
    property string icon
    property real most: 260         // wide
    readonly property string label: options.find(o => o.id === value)?.label ?? ""
    signal chosen(string id)

    implicitWidth: Math.min(most, words.implicitWidth + words.x + 27)
    implicitHeight: 28
    radius: 7
    color: Theme.ink(0x0f)
    AppIcon { visible: root.icon !== ""; x: 10; y: 6; size: 16; iconName: root.icon }
    KText {
        id: words
        x: root.icon ? 32 : 10
        width: parent.width - x - 27
        anchors.verticalCenter: parent.verticalCenter
        elide: Text.ElideRight
        text: root.label
        size: 13
        weight: Font.Medium
    }
    Glyph { anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter; name: "chevron"; rotation: 90; size: 11 }
    MouseArea {
        anchors.fill: parent
        onClicked: {
            const above = mapToItem(null, 0, 0).y > root.Window.height / 2;
            Stage.menus.open({
                items: root.options.map(o => ({type: "action", id: o.id, label: o.label, shortcut: "", enabled: true, checked: o.id === root.value})),
                anchor: mapToItem(null, 0, above ? -4 : height + 4),
                above,
                done: id => { if (id && id !== root.value) root.chosen(id); }
            });
        }
    }
}
