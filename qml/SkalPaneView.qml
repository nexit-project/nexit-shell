import QtQuick

// A pane with its terminal, or two of them with a line that can be dragged.
Item {
    id: root

    required property var pane
    required property var view  // the SkalView it is in

    readonly property SkalWindow skal: view.skal
    readonly property var session: pane?.session ?? null
    readonly property var first: pane?.first ?? null
    // Later: what is made for the halves changes the pane again.
    property bool divided: false
    onFirstChanged: Qt.callLater(() => divided = first !== null)

    Loader {
        anchors.fill: parent
        active: root.session !== null
        sourceComponent: Item {
            id: one
            readonly property bool current: root.skal?.active === root.session
            TerminalItem {
                id: terminal
                anchors.fill: parent
                session: root.session
                window: root.skal
                settings: Skal.settings
                fontSize: root.skal?.fontSize ?? 13
                active: one.current && root.view.hasKeys && !root.view.searching
                onPressed: {
                    Sora.shell.focusWindow(root.view.win.windowId);
                    root.skal.activate(root.session);
                    // Back from the search field
                    if (root.view.searching)
                        forceActiveFocus();
                }
                onLinkWanted: link => Skal.openLink(link)
                onMenuWanted: (at, link) => {
                    const skal = root.skal;
                    Stage.menus.open({
                        items: Skal.contextMenu(skal, link),
                        anchor: mapToItem(null, at.x, at.y),
                        done: id => { if (id) Skal.contextAction(skal, id, link); }
                    });
                }
            }
            Rectangle {
                anchors.fill: parent
                visible: (root.skal?.tab?.divided ?? false) && !one.current
                color: Qt.alpha(root.view.paper, 0.35)
            }

            // The scroll bar shows for a moment while the text moves.
            Rectangle {
                id: thumb
                readonly property int all: root.session?.lines ?? 0
                readonly property int shown: root.session?.shownLines ?? 0
                readonly property int above: root.session?.topLine ?? 0
                readonly property bool needed: all > shown
                readonly property real room: one.height - 8 - height
                anchors.right: parent.right
                anchors.rightMargin: 2
                y: 4 + (needed ? room * above / (all - shown) : 0)
                width: 7
                height: needed ? Math.max(24, (one.height - 8) * shown / all) : 0
                radius: 3.5
                visible: needed && opacity > 0
                opacity: 0
                color: Qt.alpha(root.view.ink, grip.containsMouse || grip.pressed ? 0.5 : 0.35)
                // At the end the text only grows: nothing to show.
                onAboveChanged: {
                    if (above < all - shown || grip.pressed) {
                        opacity = 1;
                        rest.restart();
                    }
                }
                Behavior on opacity { NumberAnimation { duration: Theme.medium } }
                Timer {
                    id: rest
                    interval: 900
                    onTriggered: if (grip.pressed || grip.containsMouse) restart(); else thumb.opacity = 0
                }
                MouseArea {
                    id: grip
                    property real from
                    anchors.fill: parent
                    anchors.leftMargin: -4
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: Qt.ArrowCursor
                    onPressed: mouse => from = mouse.y
                    onPositionChanged: mouse => {
                        if (pressed && thumb.room > 0)
                            root.session.topLine = Math.round((thumb.y - 4 + mouse.y - from) / thumb.room * (thumb.all - thumb.shown));
                    }
                }
            }
        }
    }
    Loader {
        anchors.fill: parent
        active: root.divided
        sourceComponent: Item {
            id: two
            readonly property bool vertical: root.pane?.vertical ?? false
            readonly property real whole: vertical ? height : width
            readonly property real at: Math.round(whole * (root.pane?.ratio ?? 0.5))
            // A pane holds panes: only a Loader can make one inside of itself.
            Loader {
                width: two.vertical ? two.width : two.at
                height: two.vertical ? two.at : two.height
                Component.onCompleted: setSource("SkalPaneView.qml", {pane: Qt.binding(() => root.pane?.first ?? null), view: root.view})
            }
            Loader {
                x: two.vertical ? 0 : two.at + 1
                y: two.vertical ? two.at + 1 : 0
                width: two.width - x
                height: two.height - y
                Component.onCompleted: setSource("SkalPaneView.qml", {pane: Qt.binding(() => root.pane?.second ?? null), view: root.view})
            }
            Rectangle {
                x: two.vertical ? 0 : two.at
                y: two.vertical ? two.at : 0
                width: two.vertical ? two.width : 1
                height: two.vertical ? 1 : two.height
                color: root.view.over(0.22)
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -4
                    preventStealing: true
                    cursorShape: two.vertical ? Qt.SplitVCursor : Qt.SplitHCursor
                    onPositionChanged: mouse => {
                        if (two.whole < 120)
                            return;
                        const p = mapToItem(two, mouse.x, mouse.y), at = two.vertical ? p.y : p.x;
                        root.pane.ratio = Math.max(50, Math.min(two.whole - 50, at)) / two.whole;
                    }
                    onDoubleClicked: root.pane.ratio = 0.5
                }
            }
        }
    }
}
