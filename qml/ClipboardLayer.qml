import QtQuick

// What was copied last, latest first. Choosing copies it again and pastes it.
QuickPanel {
    id: root

    property var items: []
    property int chosen: 0

    open: ClipboardHistory.open
    panelWidth: 520
    fieldSize: 17
    fieldPadding: 13
    placeholder: "Clipboard History"
    onTextChanged: { chosen = 0; find(); }
    onOpenChanged: { chosen = 0; find(); view.contentY = -view.topMargin; }
    onMoved: by => {
        if (!items.length)
            return;
        chosen = (chosen + by + items.length) % items.length;
        const row = rows.itemAt(chosen);
        scroller.glideTo(row.y + 8 + row.height / 2 - view.height / 2);
    }
    onAccepted: if (items.length) ClipboardHistory.choose(items[chosen].number)
    onEscaped: ClipboardHistory.close()
    onClosed: ClipboardHistory.close()

    function find() {
        items = open ? ClipboardHistory.find(text) : [];
        chosen = Math.max(0, Math.min(chosen, items.length - 1));
    }
    Connections {
        target: ClipboardHistory
        function onChanged() { root.find(); }
    }

    component Line: Rectangle { width: parent?.width ?? 0; height: 1; color: Theme.ink(0x1a) }

    Line {}
    KText {
        visible: !root.items.length
        x: 20
        lineHeight: 56
        size: 13
        color: Theme.muted
        text: !ClipboardHistory.remember ? "The history is off." : !ClipboardHistory.count ? "What you copy appears here." : "No Results"
    }
    Item {
        visible: root.items.length > 0
        width: parent.width
        height: Math.min(root.most - 2 - foot.height, column.height + 16)
        Flickable {
            id: view
            anchors.fill: parent
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            topMargin: 8
            bottomMargin: 8
            contentHeight: column.height
            interactive: contentHeight + 16 > height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: column
                width: parent.width
                Repeater {
                    id: rows
                    model: root.items.length
                    Rectangle {
                        id: row
                        required property int index
                        readonly property var item: root.items[index] ?? ({})
                        readonly property bool lit: root.chosen === index
                        width: column.width
                        height: Math.max(36, (item.picture ? 72 : words.height) + 14)
                        radius: 10
                        color: lit ? Qt.alpha(Theme.accent, 0.3) : "transparent"
                        KText {
                            id: words
                            visible: !row.item.picture
                            x: 12
                            width: parent.width - 44
                            anchors.verticalCenter: parent.verticalCenter
                            text: row.item.text ?? ""
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }
                        Image {
                            x: 12
                            y: 7
                            width: parent.width - 44
                            height: 72
                            source: row.item.picture ?? ""
                            sourceSize.height: Math.round(72 * Screen.devicePixelRatio)
                            fillMode: Image.PreserveAspectFit
                            horizontalAlignment: Image.AlignLeft
                        }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            property point last: Qt.point(-1, -1)
                            onPositionChanged: mouse => {
                                const at = mapToItem(root, mouse.x, mouse.y);
                                if (last.x >= 0 && (at.x !== last.x || at.y !== last.y))
                                    root.chosen = row.index;
                                last = at;
                            }
                            onExited: last = Qt.point(-1, -1)
                            onClicked: ClipboardHistory.choose(row.item.number)
                        }
                        Glyph {
                            visible: row.lit
                            anchors.right: parent.right
                            anchors.rightMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            name: "close"
                            size: 12
                            color: Theme.ink(0x80)
                            MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: ClipboardHistory.remove(row.item.number) }
                        }
                    }
                }
            }
        }
        Scroller { id: scroller; view: view }
    }
    Line {}
    Item {
        id: foot
        width: parent.width
        height: 46
        KText { id: says; x: 20; anchors.verticalCenter: parent.verticalCenter; text: "Remember what is copied"; size: 12; color: Theme.muted }
        KlaraSwitch {
            anchors.left: says.right
            anchors.leftMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            on: ClipboardHistory.remember
            onToggled: ClipboardHistory.remember = !ClipboardHistory.remember
        }
        KlaraButton {
            anchors.right: parent.right
            anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            text: "Clear All"
            enabled: ClipboardHistory.count > 0
            onTapped: ClipboardHistory.clear()
        }
    }
}
