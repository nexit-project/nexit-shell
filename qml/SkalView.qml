import QtQuick

// Contents of a window of Skal: title, tabs, panes, and what it asks.
Item {
    id: root

    required property TrackedWindow win
    required property bool focused
    required property real radius
    readonly property SkalWindow skal: Skal.windowFor(win.windowId)
    // The shell says who has the keyboard. What is asked gets its keys through
    // the terminal too.
    readonly property bool hasKeys: focused && !Sora.shell.takesKeyboard && !Stage.menus?.active

    readonly property bool dark: Skal.settings.dark
    readonly property color paper: Skal.settings.background
    readonly property color ink: dark ? "#ffffff" : "#000000"
    function over(alpha: real): color {
        return Qt.tint(paper, Qt.alpha(ink, alpha));
    }

    Component.onDestruction: Skal.release(win.windowId)

    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: root.paper
    }
    Rectangle {
        id: bar
        width: parent.width
        height: 38 + (tabs.visible ? 30 : 0)
        topLeftRadius: root.radius
        topRightRadius: root.radius
        color: root.over(0.07)

        WindowDragArea {
            width: parent.width
            height: 38
            win: root.win
        }
        WindowButtons {
            x: 14
            y: (38 - height) / 2
            win: root.win
            focused: root.focused
        }
        KText {
            x: 86
            y: (38 - height) / 2
            width: parent.width - 172
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: root.skal?.title ?? ""
            weight: Font.DemiBold
            color: Qt.alpha(root.ink, root.focused ? 0.8 : 0.4)
        }
        SkalGlyphButton {
            anchors.right: parent.right
            anchors.rightMargin: 8
            y: (38 - height) / 2
            name: "plus"
            ink: root.ink
            onTapped: root.skal.act("new_tab")
        }
        Row {
            id: tabs
            readonly property var all: root.skal?.tabs ?? []
            visible: all.length > 1
            x: 6
            y: 38
            width: parent.width - 12
            height: 26
            Repeater {
                model: tabs.all
                Item {
                    id: tab
                    required property var modelData
                    required property int index
                    readonly property bool shown: index === root.skal?.current
                    width: tabs.width / tabs.all.length
                    height: 26
                    Rectangle {
                        anchors.fill: parent
                        anchors.leftMargin: 2
                        anchors.rightMargin: 2
                        radius: 7
                        color: root.over(tab.shown ? 0.2 : hover.hovered ? 0.14 : 0.1)
                    }
                    HoverHandler { id: hover }
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                        onPressed: mouse => {
                            Sora.shell.focusWindow(root.win.windowId);
                            if (mouse.button === Qt.LeftButton)
                                root.skal.current = tab.index;
                        }
                        onClicked: mouse => {
                            if (mouse.button === Qt.MiddleButton)
                                root.skal.closeTab(tab.index);
                        }
                    }
                    KText {
                        x: 26
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 52
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        text: tab.modelData?.active?.title ?? ""
                        size: 12
                        weight: tab.shown ? Font.DemiBold : Font.Normal
                        color: Qt.alpha(root.ink, tab.shown ? 0.9 : 0.55)
                    }
                    SkalGlyphButton {
                        x: 8
                        anchors.verticalCenter: parent.verticalCenter
                        visible: hover.hovered
                        size: 16
                        name: "close"
                        ink: root.ink
                        onTapped: root.skal.closeTab(tab.index)
                    }
                    Rectangle {
                        visible: tab.modelData?.bell ?? false
                        anchors.right: parent.right
                        anchors.rightMargin: 13
                        anchors.verticalCenter: parent.verticalCenter
                        width: 6
                        height: 6
                        radius: 3
                        color: "#ff9f0a"
                    }
                }
            }
        }
    }
    SkalPaneView {
        anchors.top: bar.bottom
        anchors.bottom: parent.bottom
        width: parent.width
        pane: root.skal?.tab?.root ?? null
        view: root
    }

    // ── search ──────────────────────────────────────────────────────────────
    Rectangle {
        id: find
        readonly property var search: root.skal?.search ?? null
        readonly property alias typing: field.activeFocus
        visible: search !== null
        anchors.right: parent.right
        anchors.rightMargin: 14
        y: bar.height + 8
        width: parts.width + 12
        height: 40
        radius: 10
        color: Theme.sheet
        border.width: 1
        border.color: Theme.ink(0x1a)
        onSearchChanged: field.text = search?.query ?? ""

        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
        Row {
            id: parts
            x: 6
            y: 6
            height: 28
            Rectangle {
                width: 190
                height: 28
                radius: 7
                color: Theme.field
                border.width: 2
                border.color: field.activeFocus ? "#800a84ff" : Theme.ink(0x1a)
                KText { x: 9; anchors.verticalCenter: parent.verticalCenter; visible: field.text === ""; text: "Find"; size: 13; color: Theme.ink(0x66) }
                TextInput {
                    id: field
                    anchors.fill: parent
                    anchors.leftMargin: 9
                    anchors.rightMargin: 9
                    clip: true
                    verticalAlignment: TextInput.AlignVCenter
                    font.pixelSize: 13
                    color: Theme.text
                    selectionColor: Qt.alpha(Theme.accent, 0.3)
                    selectedTextColor: Theme.text
                    selectByMouse: true
                    onTextEdited: if (find.search) find.search.query = text
                    Keys.onPressed: event => event.accepted = root.skal.searchKey(event.key, event.modifiers, event.nativeScanCode)
                }
            }
            KText {
                width: 76
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignHCenter
                size: 11.5
                color: Theme.ink(0x99)
                text: {
                    const s = find.search;
                    return !s || s.query === "" ? "" : s.count === 0 ? "Not found" : s.position + " of " + s.count + (s.more ? "+" : "");
                }
            }
            SkalGlyphButton { anchors.verticalCenter: parent.verticalCenter; name: "up"; ink: Theme.ink(0xff); onTapped: find.search.step(1) }
            SkalGlyphButton { anchors.verticalCenter: parent.verticalCenter; name: "down"; ink: Theme.ink(0xff); onTapped: find.search.step(-1) }
            SkalGlyphButton { anchors.verticalCenter: parent.verticalCenter; name: "close"; ink: Theme.ink(0xff); onTapped: root.skal.closeSearch() }
        }
        Connections {
            target: root.skal
            function onSearchWanted() {
                field.forceActiveFocus();
                field.selectAll();
            }
        }
    }
    readonly property bool searching: find.visible && find.typing

    // ── questions and settings ──────────────────────────────────────────────
    Rectangle {
        anchors.fill: parent
        visible: root.skal?.modal ?? false
        radius: root.radius
        color: "#66000000"
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onWheel: wheel => wheel.accepted = true; onPressed: Sora.shell.focusWindow(root.win.windowId) }

        SkalSheet {
            anchors.centerIn: parent
            visible: root.skal?.question.title !== undefined
            width: Math.min(340, parent.width - 24)
            title: root.skal?.question.title ?? ""
            KText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                size: 12
                color: Theme.ink(0xb3)
                text: root.skal?.question.message ?? ""
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 8
                KlaraButton { text: "Cancel"; onTapped: root.skal.answer(false) }
                KlaraButton { text: "Terminate"; primary: true; onTapped: root.skal.answer(true) }
            }
        }
        Loader {
            active: root.skal?.settingsOpen ?? false
            anchors.centerIn: parent
            sourceComponent: SkalSettingsSheet {
                scale: Math.min(1, (root.height - 16) / height, (root.width - 16) / width)
                onDone: root.skal.closeSettings()
            }
        }
    }
}
