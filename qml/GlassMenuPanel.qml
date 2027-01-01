import QtQuick

// A menu in Klara Glass. Mouse: pointing highlights, a click selects. Keys:
// up and down skip what cannot be chosen, Return and Space select, Right opens
// a submenu; else Left and Right go to the neighbouring menu.
FocusScope {
    id: root

    property var items: []
    property real minWidth: 220
    property real maxHeight: 10000
    property bool takesKeys: true
    property int highlight: -1
    property int openSub: -1
    property bool subHasKeys: false

    signal selected(string id)
    signal dismissed()
    signal leftPressed()
    signal rightPressed()
    signal entered()

    width: Math.max(minWidth, _widest) + 10
    height: Math.min(maxHeight, column.height + 10)
    property real _widest: 0

    Component.onCompleted: if (takesKeys) keys.forceActiveFocus()
    onItemsChanged: {
        highlight = -1;
        openSub = -1;
        _widest = 0;
        if (takesKeys)
            keys.forceActiveFocus();
    }

    function usable(i: int): bool {
        return i >= 0 && i < items.length && items[i].type !== "divider" && items[i].enabled;
    }
    function move(by: int) {
        let i = highlight < 0 ? (by > 0 ? -1 : items.length) : highlight;
        for (let n = 0; n < items.length; ++n) {
            i = (i + by + items.length) % items.length;
            if (!usable(i))
                continue;
            highlight = i;
            const row = rows.itemAt(i);
            if (flick.contentHeight > flick.height)
                flick.contentY = Math.max(0, Math.min(row.y + row.height / 2 - flick.height / 2, flick.contentHeight - flick.height));
            return;
        }
    }
    function choose(i: int, byKey: bool) {
        if (!usable(i))
            return;
        if (items[i].type === "sub") {
            subHasKeys = byKey;
            openSub = i;
        } else if (!blink.running) {
            blink.chosen = i;
            blink.start();
        }
    }

    // What was chosen blinks once before the menu goes.
    SequentialAnimation {
        id: blink
        property int chosen: -1
        property bool off: false
        PropertyAction { target: blink; property: "off"; value: true }
        PauseAnimation { duration: 60 }
        PropertyAction { target: blink; property: "off"; value: false }
        PauseAnimation { duration: 60 }
        onFinished: root.selected(root.items[chosen].id)
    }

    Timer {
        // On the way to an open submenu the pointer crosses other entries.
        id: pointing
        property int at: -1
        onTriggered: {
            root.subHasKeys = false;
            root.openSub = root.usable(at) && root.items[at].type === "sub" ? at : -1;
        }
    }

    GlassSurface {
        anchors.fill: parent
        radius: Theme.menuRadius
        blurSigma: 30
        solid: 0.72
        behind: Stage.desktop
    }
    HoverHandler {
        onHoveredChanged: if (hovered) root.entered()
    }
    Item {
        id: keys
        focus: true
        Keys.onPressed: event => {
            const sub = root.usable(root.highlight) && root.items[root.highlight].type === "sub";
            switch (event.key) {
            case Qt.Key_Down: root.move(1); break;
            case Qt.Key_Up: root.move(-1); break;
            case Qt.Key_Left: root.leftPressed(); break;
            case Qt.Key_Right: sub ? root.choose(root.highlight, true) : root.rightPressed(); break;
            case Qt.Key_Escape: root.dismissed(); break;
            case Qt.Key_Return:
            case Qt.Key_Enter:
            case Qt.Key_Space: root.choose(root.highlight, true); break;
            default: return;
            }
            event.accepted = true;
        }
    }
    Flickable {
        id: flick
        anchors.fill: parent
        anchors.margins: 5
        contentHeight: column.height
        interactive: contentHeight > height
        clip: interactive
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: column
            width: parent.width
            Repeater {
                id: rows
                model: root.items.length
                Item {
                    id: row
                    required property int index
                    readonly property var entry: root.items[index] ?? ({})
                    readonly property bool line: entry.type === "divider"
                    readonly property bool lit: (blink.running ? blink.chosen === index && !blink.off : root.highlight === index) && !!entry.enabled
                    readonly property color quiet: lit ? "#d9ffffff" : Qt.alpha(Theme.glassText, entry.enabled ? 0.45 : 0.28)
                    readonly property real wanted: line ? 0 : 6 + 18 + label.implicitWidth + 28 + (keysText.visible ? keysText.implicitWidth : 0) + (arrow.visible ? arrow.implicitWidth : 0) + 10

                    onWantedChanged: root._widest = Math.max(root._widest, wanted)
                    Component.onCompleted: root._widest = Math.max(root._widest, wanted)
                    width: column.width
                    height: line ? 11 : Theme.menuItemHeight

                    Rectangle {
                        visible: row.line
                        x: 10
                        y: 5
                        width: parent.width - 20
                        height: 1
                        color: Qt.alpha(Theme.glassText, 0.1)
                    }
                    Rectangle {
                        anchors.fill: parent
                        visible: row.lit
                        radius: Theme.menuItemRadius
                        color: Theme.accent
                    }
                    KText {
                        x: 6
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !!row.entry.checked
                        text: "✓"
                        size: 12
                        color: label.color
                    }
                    KText {
                        id: label
                        x: 24
                        anchors.verticalCenter: parent.verticalCenter
                        text: row.entry.label ?? ""
                        color: !row.entry.enabled ? Qt.alpha(Theme.glassText, 0.28) : row.lit ? "#ffffff" : Theme.glassText
                    }
                    KText {
                        id: keysText
                        visible: !!row.entry.shortcut
                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        text: row.entry.shortcut ?? ""
                        size: 13
                        color: row.quiet
                    }
                    KText {
                        id: arrow
                        visible: row.entry.type === "sub"
                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        text: "›"
                        size: 16
                        lineHeight: 16
                        color: row.quiet
                    }
                    MouseArea {
                        anchors.fill: parent
                        enabled: !row.line
                        hoverEnabled: true
                        onEntered: {
                            root.highlight = root.usable(row.index) ? row.index : -1;
                            pointing.stop();
                            if (root.openSub === row.index || root.openSub < 0 && row.entry.type !== "sub")
                                return;
                            pointing.interval = root.openSub < 0 ? 120 : 220;
                            pointing.at = row.index;
                            pointing.start();
                        }
                        onExited: {
                            if (root.highlight === row.index && root.openSub !== row.index)
                                root.highlight = -1;
                        }
                        onClicked: root.choose(row.index, false)
                    }
                }
            }
        }
    }
    Loader {
        // By its URL: a component cannot name itself.
        id: sub
        active: root.openSub >= 0
        source: "GlassMenuPanel.qml"
        onLoaded: {
            item.minWidth = 180;
            item.takesKeys = root.subHasKeys;
            item.items = root.items[root.openSub].items;
            if (root.subHasKeys)
                item.move(1);
            const row = rows.itemAt(root.openSub);
            const at = row.mapToItem(root, 0, 0), right = at.x + row.width + 3;
            const scene = root.mapToItem(null, right, at.y - 5), window = root.Window;
            x = Qt.binding(() => scene.x + item.width > window.width - 6 ? at.x - item.width - 3 : right);
            y = Qt.binding(() => at.y - 5 + Math.max(Theme.paneHeight + 4, Math.min(scene.y, window.height - item.height - 8)) - scene.y);
        }
        Connections {
            target: sub.item
            function onSelected(id) { root.selected(id); }
            function onDismissed() { root.dismissed(); }
            function onRightPressed() { root.rightPressed(); }
            function onLeftPressed() {
                root.openSub = -1;
                keys.forceActiveFocus();
            }
            function onEntered() {
                pointing.stop();
                root.highlight = root.openSub;
            }
        }
    }
}
