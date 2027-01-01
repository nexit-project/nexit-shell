import QtQuick

GlassSurface {
    id: root

    required property TrackedWindow win
    required property FilesWindow files
    required property bool focused

    radius: 8
    elevation: 0
    tint: Theme.sidebar
    paper: Theme.paper
    paperRect: {
        // Where the window ends at the edge of the screen nothing else shines in.
        const s = sceneRect, far = 1000;
        return Qt.rect(s.x <= 8 ? -far : -8, s.y <= 8 ? -far : -8,
                       (s.x <= 8 ? far : 8) + (s.x - 8 + win.rect.width >= (Stage.scene?.width ?? 0) ? far : win.rect.width),
                       (s.y <= 8 ? far : 8) + (s.bottom + 8 >= (Stage.scene?.height ?? 0) ? far : height + 8));
    }

    WindowDragArea {
        width: parent.width
        height: 40
        win: root.win
    }
    WindowButtons {
        x: 12
        y: (40 - height) / 2
        win: root.win
        focused: root.focused
    }
    FilesPlaces {
        anchors.fill: parent
        anchors.topMargin: 40
        files: root.files
    }
}
