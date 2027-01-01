import QtQuick

// A live, blurred picture of a part of `target`; `result` is the texture.
Item {
    id: root

    property Item target
    property rect region // in the coordinates of `target`
    property real sigma: 24
    readonly property Item result: done

    readonly property size small: Qt.size(Math.max(1, Math.ceil(region.width / 4)), Math.max(1, Math.ceil(region.height / 4)))
    visible: false
    width: small.width
    height: small.height

    component Pass: ShaderEffect {
        property var source
        property real sigma: root.sigma / 4
        property vector2d stride
        width: root.small.width
        height: root.small.height
        blending: false
        fragmentShader: "qrc:/shaders/blur.frag.qsb"
    }

    ShaderEffectSource {
        id: behind
        sourceItem: root.target
        sourceRect: root.region
        textureSize: Qt.size(root.small.width * 2, root.small.height * 2)
        width: root.small.width
        height: root.small.height
    }
    Pass {
        id: across
        source: behind
        stride: Qt.vector2d(1 / root.small.width, 0)
    }
    ShaderEffectSource {
        id: half
        sourceItem: across
        width: root.small.width
        height: root.small.height
    }
    Pass {
        id: down
        source: half
        stride: Qt.vector2d(0, 1 / root.small.height)
    }
    ShaderEffectSource {
        id: done
        sourceItem: down
        width: root.small.width
        height: root.small.height
    }
}
