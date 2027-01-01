import QtQuick

// Close, minimize and fullscreen.
Row {
    id: root

    required property TrackedWindow win
    required property bool focused

    spacing: 8
    rightPadding: 8

    HoverHandler {
        id: hover
    }

    component Dot: Rectangle {
        id: dot
        property color tone
        property string glyph
        property bool usable: true
        signal tapped(bool alt)

        width: 13
        height: 13
        radius: 6.5
        color: (root.focused || hover.hovered) && usable ? tone : Theme.dark ? "#5c5c61" : "#d0d0d4"
        Rectangle {
            anchors.fill: parent
            radius: 6.5
            color: "transparent"
            border.width: 0.5
            border.pixelAligned: false
            border.color: "#1f000000"
        }
        KText {
            anchors.centerIn: parent
            visible: hover.hovered && dot.usable
            text: dot.glyph
            size: 9
            lineHeight: 9
            weight: Font.Bold
            letterSpacing: 0
            color: "#99000000"
        }
        MouseArea {
            anchors.fill: parent
            enabled: dot.usable
            onPressed: Sora.shell.focusWindow(root.win.windowId)
            onClicked: mouse => dot.tapped(mouse.modifiers & Qt.AltModifier)
        }
    }

    Dot {
        tone: "#ff5f57"
        glyph: "×"
        onTapped: Sora.shell.closeWindow(root.win.windowId)
    }
    Dot {
        // A dialog goes into the Dock with its window, not alone.
        tone: "#febc2e"
        glyph: "–"
        usable: !root.win.dialog
        onTapped: Sora.shell.minimizeWindow(root.win.windowId)
    }
    Dot {
        // Fullscreen; with Alt held: zoom. Grey on a window of one size.
        tone: "#28c840"
        glyph: root.win.fullscreen ? "↙" : "↗"
        usable: !root.win.fixedSize
        onTapped: alt => alt ? Sora.shell.toggleZoom(root.win.windowId) : Sora.shell.toggleFullscreen(root.win.windowId)
    }
}
