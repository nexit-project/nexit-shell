import QtQuick

// How every terminal looks.
SkalSheet {
    id: root

    signal done()
    readonly property SkalSettings settings: Skal.settings

    title: "Skal Settings"
    Grid {
        anchors.horizontalCenter: parent.horizontalCenter
        columns: 3
        columnSpacing: 12
        rowSpacing: 10
        Repeater {
            model: root.settings.profiles
            Item {
                id: card
                required property var modelData
                readonly property bool chosen: modelData.name === root.settings.profile
                width: 108
                height: 62 + 4 + label.height
                Rectangle {
                    width: 108
                    height: 62
                    radius: 8
                    color: card.modelData.background
                    border.width: card.chosen ? 2.5 : 1
                    border.color: card.chosen ? Theme.accent : Theme.ink(0x33)
                    Text {
                        readonly property var c: card.modelData.colors
                        function part(text: string, color: color): string { return `<font color="${color}">${text}</font>`; }
                        x: 8
                        y: 8
                        textFormat: Text.StyledText
                        font.family: Theme.mono
                        font.pixelSize: 10
                        lineHeight: 1.2
                        text: part("~ ", c[4]) + part("ls", card.modelData.foreground) + "<br>" + part("src ", c[6]) + part("run ", c[2]) + part("a.zip", c[1])
                              + "<br>" + part("~ ", c[4]) + part("█", card.modelData.cursor)
                    }
                }
                KText {
                    id: label
                    y: 66
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: card.modelData.name
                    size: 11.5
                    weight: card.chosen ? Font.DemiBold : Font.Normal
                }
                MouseArea { anchors.fill: parent; onClicked: root.settings.profile = card.modelData.name }
            }
        }
    }
    Item {
        width: parent.width
        height: 28
        KText { anchors.verticalCenter: parent.verticalCenter; text: "Font size" }
        Row {
            anchors.right: parent.right
            KlaraButton { width: 40; text: "−"; enabled: root.settings.fontSize > root.settings.leastFont; onTapped: root.settings.fontSize -= 1 }
            KText { anchors.verticalCenter: parent.verticalCenter; width: 44; horizontalAlignment: Text.AlignHCenter; text: Math.round(root.settings.fontSize) }
            KlaraButton { width: 40; text: "+"; enabled: root.settings.fontSize < root.settings.mostFont; onTapped: root.settings.fontSize += 1 }
        }
    }
    Item {
        width: parent.width
        height: 28
        KText { anchors.verticalCenter: parent.verticalCenter; text: "Cursor" }
        Row {
            anchors.right: parent.right
            spacing: 6
            Repeater {
                model: [["block", "Block"], ["bar", "Bar"], ["underline", "Underline"]]
                KlaraButton {
                    required property var modelData
                    text: modelData[1]
                    primary: root.settings.cursor === modelData[0]
                    onTapped: root.settings.cursor = modelData[0]
                }
            }
        }
    }
    KlaraButton { anchors.right: parent.right; text: "Done"; primary: true; onTapped: root.done() }
}
