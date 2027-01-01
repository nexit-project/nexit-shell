import QtQuick

// The search for apps, settings and files.
QuickPanel {
    id: root

    property var items: []
    property int chosen: 0

    open: Search.open
    placeholder: "Search apps, settings and files"
    onTextChanged: {
        chosen = 0;
        find();
        view.contentY = 0;
    }
    onMoved: by => {
        if (!items.length)
            return;
        chosen = (chosen + by + items.length) % items.length;
        const row = rows.itemAt(chosen);
        scroller.glideTo(row.y + 4 + row.height / 2 - view.height / 2);
    }
    onAccepted: control => { if (items.length) Search.choose(items[chosen], control); }
    onEscaped: text === "" ? Search.close() : clear()
    onClosed: Search.close()

    function find() {
        items = open ? Search.find(text) : [];
        chosen = Math.max(0, Math.min(chosen, items.length - 1));
    }
    Connections {
        // The names of the files are there now; they come after the rest.
        target: Search
        function onFilesChanged() { root.find(); }
    }

    Rectangle {
        visible: list.visible
        width: parent.width
        height: 1
        color: Theme.ink(0x1a)
    }
    Item {
        id: list
        visible: root.text.trim() !== ""
        width: parent.width
        height: visible ? Math.min(root.most - 1, column.height + 12) : 0

        Flickable {
            id: view
            anchors.fill: parent
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            topMargin: 4
            bottomMargin: 8
            contentHeight: column.height
            interactive: contentHeight + 12 > height
            clip: true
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
                        readonly property var item: root.items[index] ?? ({})
                        readonly property bool head: index === 0 || root.items[index - 1]?.group !== item.group
                        width: column.width
                        height: 38 + (head ? 28 : 0)
                        KText { visible: row.head; x: 12; y: 10; text: row.item.group ?? ""; size: 11.5; weight: Font.DemiBold; color: Theme.muted }
                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width
                            height: 38
                            radius: 10
                            color: root.chosen === row.index ? Qt.alpha(Theme.accent, 0.3) : "transparent"
                            AppIcon { id: icon; x: 12; anchors.verticalCenter: parent.verticalCenter; size: 26; iconName: row.item.icon ?? "" }
                            KText {
                                x: 50
                                width: row.item.where ? (parent.width - 74) * 0.6 : parent.width - 62
                                anchors.verticalCenter: parent.verticalCenter
                                text: row.item.name ?? ""
                                elide: Text.ElideRight
                                size: 14
                            }
                            KText {
                                anchors.right: parent.right
                                anchors.rightMargin: 12
                                width: (parent.width - 74) * 0.4
                                anchors.verticalCenter: parent.verticalCenter
                                horizontalAlignment: Text.AlignRight
                                text: row.item.where ?? ""
                                elide: Text.ElideRight
                                size: 11.5
                                color: Theme.muted
                            }
                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                // Only when the pointer moves, not when the row appears below it.
                                property point last: Qt.point(-1, -1)
                                onPositionChanged: mouse => {
                                    const at = mapToItem(root, mouse.x, mouse.y);
                                    if (last.x >= 0 && (at.x !== last.x || at.y !== last.y))
                                        root.chosen = row.index;
                                    last = at;
                                }
                                onExited: last = Qt.point(-1, -1)
                                onClicked: mouse => Search.choose(row.item, mouse.modifiers & Qt.ControlModifier)
                            }
                        }
                    }
                }
                KText {
                    visible: text !== ""
                    x: 12
                    lineHeight: 40
                    size: 13
                    color: Theme.muted
                    text: Search.loading ? "Looking through your files…" : root.items.length ? "" : "No Results"
                }
            }
        }
        Scroller { id: scroller; view: view }
    }
}
