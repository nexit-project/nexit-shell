import QtQuick

// All apps over the blurred wallpaper. Typing filters; arrows, Return and Esc
// work.
Item {
    id: root

    property real bottomInset: 78
    readonly property bool open: Sora.shell.appGridOpen
    readonly property var items: {
        Sora.revision;
        return Sora.shell.searchApps(query.text);
    }

    readonly property real side: Math.max(40, width * 0.08)
    readonly property real gridWidth: width - 2 * side
    readonly property real gridHeight: height - 96 - bottomInset - 48
    readonly property int columns: Math.max(3, Math.min(7, Math.floor(gridWidth / 150)))
    readonly property int rows: Math.max(1, Math.min(5, Math.floor(gridHeight / 132)))
    readonly property int perPage: columns * rows
    readonly property int pageCount: Math.max(1, Math.ceil(items.length / perPage))
    readonly property real cell: Math.min(gridHeight / rows, gridWidth / columns)
    readonly property real iconSize: Math.max(40, Math.min(96, cell * 0.56))
    property int chosen: -1
    property real wheel: 0

    property real t: open ? 1 : 0
    Behavior on t { NumberAnimation { duration: 220 } }
    readonly property real eased: Sora.easeOutCubic(t)
    visible: t > 0
    enabled: open
    opacity: eased
    scale: 1.08 - 0.08 * eased
    layer.enabled: t > 0 && t < 1

    onOpenChanged: {
        if (!open) {
            query.focus = false;
            return;
        }
        query.clear();
        chosen = -1;
        pages.positionViewAtBeginning();
        query.forceActiveFocus();
    }

    function launch(item: var) {
        Sora.shell.setAppGrid(false);
        Sora.shell.activate(item.id);
    }
    function goPage(p: int) {
        if (p < 0 || p >= pageCount)
            return;
        turn.to = p * pages.width;
        turn.restart();
        pages.page = p;
    }
    function move(by: int) {
        if (!items.length)
            return;
        chosen = chosen < 0 ? pages.page * perPage : Math.max(0, Math.min(chosen + by, items.length - 1));
        goPage(Math.floor(chosen / perPage));
    }
    function showMenu(item: var, at: point) {
        const pinned = Sora.shell.isPinned(item.id);
        Stage.menus.open({
            items: [
                {type: "action", id: "open", label: "Open", enabled: true},
                {type: "action", id: "pin", label: pinned ? "Remove from Dock" : "Keep in Dock", enabled: true}
            ],
            anchor: at,
            done: action => {
                if (action === "open")
                    root.launch(item);
                else if (action === "pin")
                    Sora.shell.togglePinned(item.id);
                if (root.open)
                    query.forceActiveFocus();
            }
        });
    }

    component White: KText {
        color: "#ffffff"
        shadow: true
    }

    GlassCover {
        anchors.fill: parent
    }
    Rectangle {
        anchors.fill: parent
        color: "#4a4650"
    }
    Image {
        anchors.fill: parent
        source: root.visible ? Sora.wallpaper(Sora.picture, "fade36", root.width, root.height, Screen.devicePixelRatio) : ""
    }
    Rectangle {
        anchors.fill: parent
        color: "#40000000"
    }
    MouseArea {
        anchors.fill: parent
        onClicked: Sora.shell.setAppGrid(false)
        onWheel: event => {
            const d = event.angleDelta;
            root.wheel -= (Math.abs(d.y) > Math.abs(d.x) ? d.y : d.x) / 2;
            if (Math.abs(root.wheel) < 40)
                return;
            const by = Math.sign(root.wheel);
            root.wheel = 0;
            if (!turn.running)
                root.goPage(pages.page + by);
        }
    }

    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 33
        width: 260
        height: 30
        radius: 8
        color: "#2effffff"
        border.width: 0.5
        border.pixelAligned: false
        border.color: "#40ffffff"
        White {
            x: 10
            anchors.verticalCenter: parent.verticalCenter
            visible: query.text === ""
            text: "Search"
            size: 14
            color: "#99ffffff"
        }
        TextInput {
            id: query
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            verticalAlignment: TextInput.AlignVCenter
            clip: true
            color: "#ffffff"
            selectionColor: "#59ffffff"
            selectedTextColor: "#ffffff"
            font.pointSize: Theme.pt(14)
            renderType: Text.NativeRendering
            onTextChanged: {
                root.chosen = -1;
                pages.positionViewAtBeginning();
                pages.page = 0;
            }
            Keys.onPressed: event => {
                switch (event.key) {
                case Qt.Key_Escape: text ? clear() : Sora.shell.setAppGrid(false); break;
                case Qt.Key_Return:
                case Qt.Key_Enter: {
                    const i = root.chosen >= 0 ? root.chosen : text.trim() ? 0 : -1;
                    if (i >= 0 && i < root.items.length)
                        root.launch(root.items[i]);
                    break;
                }
                case Qt.Key_Right: root.move(1); break;
                case Qt.Key_Left: root.move(-1); break;
                case Qt.Key_Down: root.move(root.columns); break;
                case Qt.Key_Up: root.move(-root.columns); break;
                case Qt.Key_PageDown: root.goPage(pages.page + 1); break;
                case Qt.Key_PageUp: root.goPage(pages.page - 1); break;
                default: return;
                }
                event.accepted = true;
            }
        }
    }
    White {
        anchors.centerIn: pages
        visible: root.items.length === 0
        text: "No Results"
        size: 22
    }
    ListView {
        id: pages
        property int page: 0
        y: 96
        width: parent.width
        height: root.gridHeight
        orientation: ListView.Horizontal
        snapMode: ListView.SnapOneItem
        highlightRangeMode: ListView.StrictlyEnforceRange
        boundsBehavior: Flickable.StopAtBounds
        interactive: root.pageCount > 1
        model: root.pageCount
        onMovementEnded: page = Math.round(contentX / width)
        NumberAnimation {
            id: turn
            target: pages
            property: "contentX"
            duration: 320
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.easeOutCubic
        }
        delegate: Item {
            id: page
            required property int index
            width: pages.width
            height: pages.height
            Repeater {
                model: Math.min(root.perPage, root.items.length - page.index * root.perPage)
                Item {
                    id: place
                    required property int index
                    readonly property int at: page.index * root.perPage + index
                    readonly property var item: root.items[at] ?? ({})
                    x: root.side + (index % root.columns) * width
                    y: Math.floor(index / root.columns) * height
                    width: root.gridWidth / root.columns
                    height: root.gridHeight / root.rows
                    Rectangle {
                        anchors.centerIn: parent
                        width: Math.min(root.cell, root.iconSize + 48)
                        height: 12 + root.iconSize + 8 + name.implicitHeight
                        radius: 14
                        color: place.at === root.chosen ? "#33ffffff" : "transparent"
                        AppIcon {
                            x: (parent.width - width) / 2
                            y: 6
                            size: root.iconSize
                            iconName: place.item.iconName ?? ""
                        }
                        White {
                            id: name
                            y: 14 + root.iconSize
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            text: place.item.name ?? ""
                            size: 13
                            weight: Font.Medium
                        }
                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: mouse => mouse.button === Qt.RightButton ? root.showMenu(place.item, mapToItem(null, mouse.x, mouse.y)) : root.launch(place.item)
                        }
                    }
                }
            }
        }
    }
    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - root.bottomInset - 34
        visible: root.pageCount > 1
        Repeater {
            model: root.pageCount
            Item {
                id: dot
                required property int index
                width: 20
                height: 20
                Rectangle {
                    anchors.centerIn: parent
                    width: 8
                    height: 8
                    radius: 4
                    color: dot.index === pages.page ? "#e6ffffff" : "#59ffffff"
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: root.goPage(dot.index)
                }
            }
        }
    }
}
