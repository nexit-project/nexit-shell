import QtQuick

// A panel of Klara Glass: what is behind it, blurred and bent at the edge like
// in a lens, a soft tint and light on the rim.
//
// Over the bare wallpaper ready pictures of it are used. Over anything else
// what is really there is blurred.
Item {
    id: root

    property real radius: 16
    property real blurSigma: 24
    property color tint: Theme.glass
    property real solid: 0      // at least this much of the tint, for text on it
    property real elevation: 1 // 0: no shadow
    property var paper: null    // a colour: in a window of it; the wallpaper shines in from around
    property rect paperRect     // that window, seen from here
    readonly property alias sceneRect: probe.sceneRect
    property Item behind: Stage.scene // menus and panels: Stage.desktop

    readonly property real _alpha: Math.min(1, Math.max(solid, 0.22 + (1 - Theme.transparency) * 0.68))
    readonly property bool _bare: paper === null && probe.bare && Stage.softWallpaper !== null

    BoxShadow {
        visible: root.elevation > 0
        blurRadius: 24 * root.elevation
        offsetY: 8 * root.elevation
        radius: root.radius
        color: Qt.rgba(0, 0, 0, 0.12 * root.elevation)
    }

    GlassProbe {
        id: probe
        anchors.fill: parent
        visible: !Theme.reduceTransparency
    }

    Loader {
        id: blur
        active: root.paper === null && !root._bare && !Theme.reduceTransparency && root.behind !== null && probe.sceneRect.width > 0
        sourceComponent: BlurredRegion {
            // Some room around, or the edge would blur with nothing.
            readonly property real room: root.blurSigma * 3
            readonly property real l: Math.max(0, Math.floor(probe.sceneRect.x - room))
            readonly property real t: Math.max(0, Math.floor(probe.sceneRect.y - room))
            target: root.behind
            sigma: root.blurSigma
            region: Qt.rect(l, t,
                            Math.max(4, Math.min(target.width, Math.ceil(probe.sceneRect.right + room)) - l),
                            Math.max(4, Math.min(target.height, Math.ceil(probe.sceneRect.bottom + room)) - t))
        }
    }

    ShaderEffect {
        anchors.fill: parent
        visible: !Theme.reduceTransparency && (root.paper !== null && Stage.softWallpaper !== null || root._bare || blur.item !== null)

        property real radius: Math.min(root.radius, width / 2, height / 2)
        property real tintEnd: root._alpha
        property real rim: Theme.dark ? 0.45 : 0.9
        property size size: Qt.size(width, height)
        readonly property rect from: root._bare || !blur.item ? Qt.rect(0, 0, Stage.softWallpaper?.width ?? 1, Stage.softWallpaper?.height ?? 1) : blur.item.region
        property vector2d origin: Qt.vector2d(probe.sceneRect.x - from.x, probe.sceneRect.y - from.y)
        property vector2d onScreen: Qt.vector2d(width > 0 ? probe.sceneRect.width / width : 1, height > 0 ? probe.sceneRect.height / height : 1)
        property vector2d backdrop: Qt.vector2d(from.width, from.height)
        // Not a colour: that would be multiplied with its alpha.
        property vector4d tint: Qt.vector4d(root.tint.r, root.tint.g, root.tint.b, Math.min(1, root._alpha + 0.1))
        property real shade: 0.12 * root.elevation
        property real bare: root._bare ? 1 : 0
        property real spread: root.blurSigma
        property vector4d paper: root.paper === null ? Qt.vector4d(0, 0, 0, 0) : Qt.vector4d(root.paper.r, root.paper.g, root.paper.b, 1)
        property vector4d paperRect: Qt.vector4d(root.paperRect.left, root.paperRect.top, root.paperRect.right, root.paperRect.bottom)
        property var soft: root._bare || !blur.item ? Stage.softWallpaper : blur.item.result
        property var clear: Stage.clearWallpaper
        fragmentShader: "qrc:/shaders/glass.frag.qsb"
    }

    // Reduce Transparency.
    Rectangle {
        anchors.fill: parent
        visible: Theme.reduceTransparency
        radius: root.radius
        color: root.tint
        border.width: 0.5
        border.pixelAligned: false
        border.color: Theme.dark ? "#1affffff" : "#1a000000"
    }
}
