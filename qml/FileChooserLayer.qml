import QtQuick

// Above the windows while a program asks for files.
Item {
    id: root

    readonly property ChooserSession session: Files.chooser

    Rectangle {
        // Nothing else can be clicked until it is answered.
        anchors.fill: parent
        visible: root.session !== null
        color: "#14000000"
        GlassCover { anchors.fill: parent }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onWheel: wheel => wheel.accepted = true }
        DropStop {}
    }
    Repeater {
        // Each question has a panel of its own.
        model: root.session ? [root.session] : []
        FileChooserPanel {
            id: panel
            required property var modelData
            session: modelData
            anchors.centerIn: parent
            anchors.verticalCenterOffset: Theme.paneHeight / 2
            width: Math.min(820, root.width - 48)
            height: Math.min(540, root.height - Theme.paneHeight - 48)
            NumberAnimation on scale { from: 0.94; to: 1; duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOutBack }
        }
    }
}
