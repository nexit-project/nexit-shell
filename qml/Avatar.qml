import QtQuick

// The initials of a person on a colour that always stays the same.
Rectangle {
    id: root

    property var account: ({})
    property real size: 72
    readonly property var _colors: [["#6e8bff", "#4453d6"], ["#ff9f6b", "#d9542b"], ["#5ccb9b", "#1e8a63"], ["#c98bff", "#7f3fc4"], ["#63c4e8", "#2176a8"], ["#f48fb1", "#b8406a"]][account.color ?? 0]

    width: size
    height: size
    radius: size / 2
    gradient: Gradient {
        GradientStop { position: 0; color: root._colors[0] }
        GradientStop { position: 1; color: root._colors[1] }
    }
    KText { anchors.centerIn: parent; text: root.account.initials ?? ""; size: Math.round(root.size * 0.38); weight: Font.Medium; color: "#ffffff" }
}
