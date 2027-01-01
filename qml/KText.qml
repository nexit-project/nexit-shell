import QtQuick

// Text in the Klara look. A line is 1.2 times the size high, with the baseline
// where the proportions of the font put it.
//
// Fonts come in whole pixels only; a size like 13.5 is drawn twice as large
// and scaled down.
Item {
    id: root

    property alias text: label.text
    property alias color: label.color
    property alias elide: label.elide
    property alias wrapMode: label.wrapMode
    property alias maximumLineCount: label.maximumLineCount
    property alias horizontalAlignment: label.horizontalAlignment
    property alias letterSpacing: spacing.value
    property real size: 13.5
    property int weight: Font.Normal
    property real lineHeight: size * 1.2
    property bool shadow: false

    readonly property real _k: Math.round(size) === size ? 1 : 0.5

    implicitWidth: label.implicitWidth * _k
    implicitHeight: lineHeight * label.lineCount

    QtObject {
        id: spacing
        property real value: -0.1
    }
    component Line: Text {
        font.pixelSize: Math.round(root.size / root._k)
        font.weight: root.weight
        font.letterSpacing: spacing.value / root._k
        font.hintingPreference: Font.PreferNoHinting
        renderType: Text.CurveRendering // stays sharp in a window that is scaled
        textFormat: Text.PlainText
        lineHeightMode: Text.FixedHeight
        lineHeight: root.lineHeight / root._k
        transformOrigin: Item.TopLeft
        scale: root._k
        y: root.lineHeight * Theme.ascent - baselineOffset * root._k
    }
    // A soft glow that keeps it legible on the wallpaper.
    Repeater {
        model: root.shadow ? [[0, 0.5], [0, 1.5], [1, 0.5], [-1, 0.5], [0, -0.5]] : []
        Line {
            required property var modelData
            transform: Translate { x: modelData[0] / root._k; y: modelData[1] / root._k }
            text: label.text
            width: label.width
            elide: label.elide
            wrapMode: label.wrapMode
            maximumLineCount: label.maximumLineCount
            horizontalAlignment: label.horizontalAlignment
            color: "#0d000000"
        }
    }
    // Light letters look thinner than dark ones of the same weight; drawn twice
    // their edges fill up, and the outline stays.
    Loader {
        active: label.color.hslLightness > 0.6
        sourceComponent: Line {
            text: label.text
            width: label.width
            elide: label.elide
            wrapMode: label.wrapMode
            maximumLineCount: label.maximumLineCount
            horizontalAlignment: label.horizontalAlignment
            color: label.color
        }
    }
    Line {
        id: label
        color: Theme.text
        width: root.width / root._k
    }
}
