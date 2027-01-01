import QtQuick

// The top menu bar: the mark (system menu), the focused app in bold, then its
// menus; date and time on the right.
//
// A menu opens on press. While one is open, pointing at another title goes
// there; the same title, a click outside or Esc closes it.
Item {
    id: root

    property bool solid: false
    readonly property bool opaque: solid || Theme.reduceTransparency
    readonly property bool lightText: opaque ? Theme.dark : Sora.wallpaperDark || Theme.dark && solid
    readonly property color fg: lightText ? "#ffffff" : "#e6000000"
    readonly property var menus: Sora.shell.menus

    property int openIndex: -1
    property real _slidAt: 0
    property string _app: Sora.shell.focusedAppId

    height: Theme.paneHeight
    DropStop {}

    // The focus changed while a menu was open.
    on_AppChanged: if (openIndex >= 0) Stage.menus.close()

    function openMenu(index: int) {
        const title = titles.itemAt(index);
        openIndex = index;
        Sora.shell.menuOpen = true;
        Stage.menus.open({
            items: Sora.shell.menuItems(index),
            anchor: title.mapToItem(null, 0, title.height + 3),
            top: Theme.paneHeight,
            left: () => step(-1),
            right: () => step(1),
            done: action => {
                if (openIndex === index) {
                    openIndex = -1;
                    Sora.shell.menuOpen = false;
                }
                if (action)
                    Sora.menuAction(index, action);
            }
        });
    }
    function step(by: int) {
        openMenu((openIndex + by + menus.length) % menus.length);
    }

    Rectangle {
        anchors.fill: parent
        visible: root.opaque
        color: Theme.glass
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 0.5
            color: Theme.ink(26)
        }
    }
    Rectangle {
        // Keeps the text legible on a busy wallpaper.
        anchors.fill: parent
        visible: !root.opaque
        readonly property color tone: root.lightText ? "#000000" : "#ffffff"
        gradient: Gradient {
            GradientStop { position: 0; color: root.lightText ? "#47000000" : "#8cffffff" }
            GradientStop { position: 1; color: root.lightText ? "#00000000" : "#33ffffff" }
        }
    }

    Row {
        x: 8
        height: parent.height
        Repeater {
            id: titles
            model: root.menus.length
            PaneButton {
                required property int index
                lightHighlight: root.lightText
                active: root.openIndex === index
                sidePadding: index === 0 ? 11 : 9
                contentWidth: index === 0 ? 15 : label.implicitWidth
                onPressed: {
                    if (root.openIndex !== index)
                        root.openMenu(index);
                    else if (Date.now() - root._slidAt > 500) // not just opened by pointing
                        Stage.menus.close();
                }
                onPointed: {
                    if (root.openIndex < 0 || root.openIndex === index)
                        return;
                    root._slidAt = Date.now();
                    root.openMenu(index);
                }
                KlaraLogo {
                    visible: parent.index === 0
                    anchors.centerIn: parent
                    size: 15
                    color: root.fg
                }
                KText {
                    id: label
                    visible: parent.index > 0
                    anchors.centerIn: parent
                    text: root.menus[parent.index]?.title ?? ""
                    weight: parent.index === 1 ? Font.Bold : Font.Medium
                    color: root.fg
                    shadow: !root.opaque
                }
            }
        }
    }
    PaneButton {
        anchors.right: parent.right
        anchors.rightMargin: 8
        lightHighlight: root.lightText
        sidePadding: 8
        contentWidth: clock.implicitWidth
        KText {
            id: clock
            anchors.centerIn: parent
            text: Sora.clockText
            weight: Font.Medium
            color: root.fg
            shadow: !root.opaque
        }
    }
}
