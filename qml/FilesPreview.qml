import QtQuick

// A look at files without opening them: a floating panel. Space or Esc closes
// it, the arrows go to the next one.
Item {
    id: root

    readonly property var wanted: Files.preview
    readonly property bool open: wanted.entry !== undefined
    property var shown: null        // also while it fades out
    onWantedChanged: if (wanted.entry !== undefined) shown = wanted // `open` may not know yet
    property real t: open ? 1 : 0
    Behavior on t { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: root.open ? Theme.easeOutBack : Theme.easeInCubic } }

    component Round: Rectangle {
        id: round
        property string glyph
        signal tapped()
        width: 26
        height: 26
        radius: 13
        color: Theme.ink(mouse.containsMouse ? 0x1f : 0x0d)
        Glyph { anchors.centerIn: parent; name: round.glyph; size: 12 }
        MouseArea { id: mouse; anchors.fill: parent; hoverEnabled: true; onClicked: round.tapped() }
    }

    Loader {
        active: root.shown !== null && (root.open || root.t > 0)
        enabled: root.open
        anchors.centerIn: parent
        width: Math.round(Math.min(root.width * 0.72, 960))
        height: Math.round(Math.min(root.height * 0.74, 700))
        opacity: Math.max(0, Math.min(1, root.t))
        scale: 0.88 + 0.12 * root.t
        sourceComponent: GlassSurface {
            id: panel
            readonly property var entry: root.shown.entry
            readonly property bool many: root.shown.count > 1
            radius: 18
            elevation: 2
            MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: wheel => wheel.accepted = true }
            DropStop {}
            Row {
                id: buttons
                x: 10
                y: 9
                Round { glyph: "close"; onTapped: Files.closePreview() }
                Item { visible: panel.many; width: 6; height: 1 }
                Round { visible: panel.many; glyph: "back"; onTapped: Files.stepPreview(-1) }
                Round { visible: panel.many; glyph: "forward"; onTapped: Files.stepPreview(1) }
            }
            KText {
                anchors.left: buttons.right
                anchors.right: place.left
                y: (44 - height) / 2
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                text: panel.entry.name
                size: 13.5
                weight: Font.DemiBold
            }
            KText {
                id: place
                anchors.right: parent.right
                anchors.rightMargin: 14
                width: panel.many ? 110 : 44
                y: (44 - height) / 2
                horizontalAlignment: Text.AlignRight
                text: panel.many ? (root.shown.index + 1) + " of " + root.shown.count : ""
                size: 11.5
                color: Theme.muted
            }
            FilePreview {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                anchors.topMargin: 44
                anchors.bottomMargin: 20 + about.height
                entry: panel.entry
            }
            KText {
                id: about
                width: parent.width
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 12
                horizontalAlignment: Text.AlignHCenter
                text: [panel.entry.kindText, panel.entry.isDir ? "" : panel.entry.sizeText, "Modified " + panel.entry.dateText].filter(t => t).join("  ·  ")
                size: 11.5
                color: Theme.muted
            }
        }
    }
}
