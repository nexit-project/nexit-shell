import QtQuick
import QtQuick.Shapes

// Small signs for buttons, drawn as lines.
Shape {
    id: root

    property string name
    property real size: 16
    property color color: Theme.ink(0xb3)

    readonly property var _all: ({
        list: [
            "M.32 .22 H.9 M.32 .5 H.9 M.32 .78 H.9",
            _dot(.15, .22, 1 / 16) + _dot(.15, .5, 1 / 16) + _dot(.15, .78, 1 / 16)],
        icons: ["", _box(.12, .12, .33, .33, 1.2) + _box(.55, .12, .33, .33, 1.2) + _box(.12, .55, .33, .33, 1.2) + _box(.55, .55, .33, .33, 1.2)],
        columns: [_box(.08, .15, .84, .7, 2) + "M.36 .15 V.85 M.64 .15 V.85"],
        gallery: [_box(.1, .1, .8, .52, 2), _box(.1, .72, .2, .16, 1) + _box(.4, .72, .2, .16, 1) + _box(.7, .72, .2, .16, 1)],
        plus: ["M.24 .5 H.76 M.5 .24 V.76"],
        up: ["M.26 .62 .5 .38 .74 .62"],
        down: ["M.26 .38 .5 .62 .74 .38"],
        go: ["M.28 .5 H.72 M.53 .31 L.72 .5 L.53 .69"],
        close: ["M.28 .28 .72 .72 M.72 .28 .28 .72"],
        eject: ["", "M.5 .2 L.84 .58 H.16 Z " + _box(.16, .68, .68, .12, .5)],
        search: [_dot(.42, .42, .27) + "M.62 .62 .86 .86"],
        more: [_dot(.5, .5, .42), _dot(.3, .5, 1 / 18) + _dot(.5, .5, 1 / 18) + _dot(.7, .5, 1 / 18)]
    })
    readonly property var _lines: {
        const arrow = (way, k) => [`M${.5 - way * k} ${.5 - 2 * k} L${.5 + way * k} .5 L${.5 - way * k} ${.5 + 2 * k}`];
        return name === "back" ? arrow(-1, .22) : name === "forward" ? arrow(1, .22) : name === "chevron" ? arrow(1, .18) : _all[name] ?? [];
    }
    function _dot(x: real, y: real, r: real): string {
        return `M${x - r} ${y} a${r} ${r} 0 1 1 ${2 * r} 0 a${r} ${r} 0 1 1 ${-2 * r} 0 Z `;
    }
    // `r` in pixels, the rest in parts of the size.
    function _box(x: real, y: real, w: real, h: real, r: real): string {
        const k = r / size;
        return `M${x + k} ${y} h${w - 2 * k} a${k} ${k} 0 0 1 ${k} ${k} v${h - 2 * k} a${k} ${k} 0 0 1 ${-k} ${k} h${2 * k - w} a${k} ${k} 0 0 1 ${-k} ${-k} v${2 * k - h} a${k} ${k} 0 0 1 ${k} ${-k} Z `;
    }

    implicitWidth: size
    implicitHeight: size
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
        scale: Qt.size(root.size, root.size)
        strokeColor: root.color
        strokeWidth: root.size / 11
        fillColor: "transparent"
        capStyle: ShapePath.RoundCap
        joinStyle: ShapePath.RoundJoin
        PathSvg { path: root._lines[0] ?? "" }
    }
    ShapePath {
        scale: Qt.size(root.size, root.size)
        strokeColor: "transparent"
        strokeWidth: -1
        fillColor: root.color
        PathSvg { path: root._lines[1] ?? "" }
    }
}
