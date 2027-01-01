import QtQuick

// An icon of the theme, sharp at rest. While it grows, `renderSize` keeps one
// larger picture instead of a new one for each frame.
Image {
    property string iconName
    property real size: 48
    property real renderSize: size

    width: size
    height: size
    source: iconName ? "image://icon/" + encodeURIComponent(iconName) : ""
    sourceSize: Qt.size(Math.round(renderSize * Screen.devicePixelRatio), Math.round(renderSize * Screen.devicePixelRatio))
    fillMode: Image.PreserveAspectFit
    smooth: true
    mipmap: renderSize > size
}
