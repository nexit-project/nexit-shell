pragma Singleton
import QtQuick

// Design tokens, colours and curves shared by every surface.
Item {
    readonly property bool dark: Sora.dark
    readonly property bool reduceTransparency: Sora.reduceTransparency
    readonly property real transparency: 1

    readonly property real paneHeight: 30
    readonly property real titleBarHeight: 52
    readonly property real windowRadius: 16
    readonly property real menuRadius: 12
    readonly property real menuItemRadius: 6
    readonly property real menuItemHeight: 24
    readonly property color accent: "#0a84ff"

    readonly property int fast: 140
    readonly property int medium: 240
    readonly property int funnel: 520
    readonly property int close: 180

    readonly property var easeOutCubic: [0.215, 0.61, 0.355, 1, 1, 1]
    readonly property var easeInCubic: [0.55, 0.055, 0.675, 0.19, 1, 1]
    readonly property var easeOutBack: [0.175, 0.885, 0.32, 1.275, 1, 1]

    // Black in light, white in dark, with `alpha` of 255: texts, lines, fills.
    function ink(alpha: int): color {
        return dark ? Qt.rgba(1, 1, 1, alpha / 255) : Qt.rgba(0, 0, 0, alpha / 255);
    }
    readonly property color text: ink(0xe0)
    readonly property color muted: ink(0x8c)
    // Behind the contents of a window. GTK and Qt programs have the same.
    readonly property color paper: dark ? "#2c2c2f" : "#fbfbfd"
    readonly property color field: dark ? "#1c1c1f" : "#ffffff"
    readonly property color sidebar: dark ? "#38383d" : "#e9e9ee"
    readonly property color sheet: dark ? "#2c2c30" : "#f2f2f5"
    readonly property color glass: dark ? "#242428" : "#f2f2f5"
    readonly property color glassText: dark ? "#ebffffff" : "#e0000000"

    // The part of a line above the baseline.
    readonly property real ascent: metrics.ascent / (metrics.ascent + metrics.descent)
    FontMetrics {
        id: metrics
        font.pixelSize: 100
    }

    /// Code and plain text: the first of these that is there.
    readonly property string mono: ["Consolas", "Menlo", "DejaVu Sans Mono", "Noto Sans Mono"].find(f => Qt.fontFamilies().includes(f)) ?? "monospace"
    // Fonts may have sizes like 13.5; QML has whole pixels only.
    function pt(px: real): real {
        return px * Sora.pointsPerPixel;
    }
}
