import QtQuick

// Questions, Properties and the progress of Klara Files, above the windows.
Item {
    id: root

    readonly property var dialog: Files.dialog
    readonly property var info: Files.info
    readonly property var progress: Files.progress

    // ── Properties ──────────────────────────────────────────────────────────
    Loader {
        id: infoPanel
        active: root.info.entry !== undefined
        x: root.width - 300 - 40
        y: Theme.paneHeight + 40
        onActiveChanged: {
            x = root.width - 300 - 40;
            y = Theme.paneHeight + 40;
        }
        sourceComponent: GlassSurface {
            id: panel
            readonly property var entry: root.info.entry ?? null
            width: 300
            height: 34 + 4 + rows.height + 16
            radius: 14
            tint: Theme.sheet
            MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
            DropStop {}
            MouseArea {
                property point grip
                width: parent.width
                height: 34
                onPressed: mouse => grip = Qt.point(mouse.x, mouse.y)
                onPositionChanged: mouse => {
                    infoPanel.x += mouse.x - grip.x;
                    infoPanel.y += mouse.y - grip.y;
                }
            }
            Rectangle {
                x: 12
                y: 11
                width: 12
                height: 12
                radius: 6
                color: "#ff5f57"
                MouseArea { anchors.fill: parent; onClicked: Files.closeInfo() }
            }
            KText {
                x: 34
                y: (34 - height) / 2
                width: parent.width - 68
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                text: panel.entry.displayName + " Info"
                size: 12.5
                weight: Font.DemiBold
            }
            Column {
                id: rows
                x: 16
                y: 38
                width: parent.width - 32

                component Gap: Item { width: 1 }
                component Line: Rectangle { width: rows.width; height: 1; color: Theme.ink(0x14) }

                Item {
                    width: parent.width
                    height: 48
                    FileIcon { size: 48; entry: panel.entry }
                    KText { x: 58; y: 48 / 2 - height; width: parent.width - 58; elide: Text.ElideRight; text: panel.entry.displayName; size: 13; weight: Font.Bold }
                    KText { x: 58; y: 48 / 2 + 1; text: root.info.sizeText; size: 11.5; color: Theme.muted }
                }
                Gap { height: 10 }
                Line {}
                Gap { height: 8 }
                Repeater {
                    model: root.info.rows
                    Item {
                        id: row
                        required property var modelData
                        width: rows.width
                        height: value.height + 4
                        KText { y: 2; width: 82; horizontalAlignment: Text.AlignRight; text: row.modelData.label; size: 11.5; weight: Font.DemiBold; color: Theme.ink(0x99) }
                        KText { id: value; x: 90; y: 2; width: parent.width - 90; wrapMode: Text.Wrap; text: row.modelData.value; size: 11.5 }
                    }
                }
                Column {
                    readonly property var apps: root.info.apps ?? []
                    visible: apps.length > 0
                    width: parent.width
                    Gap { height: 8 }
                    Line {}
                    Gap { height: 8 }
                    KText { text: "Open with:"; size: 11.5; weight: Font.DemiBold; color: Theme.ink(0x99) }
                    Gap { height: 4 }
                    Rectangle {
                        id: choice
                        readonly property var apps: parent.apps
                        width: parent.width
                        height: 26
                        radius: 6
                        color: Theme.field
                        border.width: 1
                        border.color: Theme.ink(0x22)
                        AppIcon { x: 9; y: 5; size: 16; iconName: choice.apps[0]?.icon ?? "" }
                        KText { x: 31; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 54; elide: Text.ElideRight; text: choice.apps[0]?.name ?? ""; size: 11.5 }
                        Glyph { anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; name: "chevron"; rotation: 90; size: 10; color: Theme.ink(0x99) }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: Stage.menus.open({
                                items: choice.apps.map((a, i) => ({type: "action", id: "" + i, label: a.name, shortcut: "", enabled: true, checked: i === 0})),
                                anchor: mapToItem(null, 0, height + 2),
                                done: id => { if (id) Files.setDefaultApp(+id); }
                            })
                        }
                    }
                    Gap { height: 4 }
                    KText { width: parent.width; wrapMode: Text.WordWrap; text: "Use this application to open all documents like this one."; size: 10.5; color: Theme.muted }
                }
            }
        }
    }

    // ── progress ────────────────────────────────────────────────────────────
    Loader {
        active: root.progress.label !== undefined
        anchors.horizontalCenter: parent.horizontalCenter
        y: Theme.paneHeight + 16
        sourceComponent: GlassSurface {
            readonly property int total: root.progress.total ?? 1
            readonly property int done: root.progress.done ?? 0
            width: 340
            height: steps.y + (total > 1 ? steps.height : -4) + 14
            radius: 14
            tint: Theme.sheet
            KText { id: label; x: 14; y: 14; width: parent.width - 28; elide: Text.ElideRight; text: root.progress.label ?? ""; size: 12.5; weight: Font.DemiBold }
            Rectangle {
                id: track
                x: 14
                y: label.y + label.height + 8
                width: parent.width - 28
                height: 6
                radius: 3
                color: Theme.ink(0x1a)
                Rectangle {
                    // Of one thing we do not know how far it is.
                    property real t: 0
                    readonly property real from: Math.max(0, parent.width * (1.4 * t - 0.4))
                    readonly property bool known: parent.parent.total > 1
                    x: known ? 0 : from
                    width: known ? parent.width * Math.min(1, parent.parent.done / parent.parent.total) : Math.max(0, Math.min(parent.width, parent.width * 1.4 * t) - from)
                    height: 6
                    radius: 3
                    color: Theme.accent
                    NumberAnimation on t { from: 0; to: 1; duration: 1100; loops: Animation.Infinite }
                }
            }
            KText { id: steps; visible: parent.total > 1; x: 14; y: track.y + 10; text: parent.done + " of " + parent.total; size: 11; color: Theme.muted }
        }
    }

    // ── questions ───────────────────────────────────────────────────────────
    Rectangle {
        // Nothing else can be clicked until it is answered.
        anchors.fill: parent
        visible: root.dialog.number !== undefined
        color: "#14000000"
        GlassCover { anchors.fill: parent }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onWheel: wheel => wheel.accepted = true }
        DropStop {}
    }
    Loader {
        id: sheet
        readonly property int number: root.dialog.number ?? 0
        active: number > 0
        anchors.centerIn: parent
        onNumberChanged: if (number) pop.restart()
        NumberAnimation { id: pop; target: sheet; property: "scale"; from: 0.92; to: 1; duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOutBack }
        sourceComponent: GlassSurface {
            width: 300
            height: all.height + 38
            radius: 18
            tint: Theme.sheet
            Column {
                id: all
                readonly property var buttons: root.dialog.buttons ?? []
                readonly property bool stacked: buttons.length > 2
                x: 20
                y: 22
                width: 260

                component Gap: Item { width: 1 }

                AppIcon { anchors.horizontalCenter: parent.horizontalCenter; size: 56; iconName: root.dialog.icon ?? "" }
                Gap { height: 12 }
                KText { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; text: root.dialog.title ?? ""; size: 13; weight: Font.Bold }
                Gap { visible: message.visible; height: 6 }
                KText { id: message; visible: text !== ""; width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; text: root.dialog.message ?? ""; size: 11.5; color: Theme.ink(0xb3) }
                Gap { visible: check.visible; height: 10 }
                Item {
                    id: check
                    visible: !!root.dialog.all
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 20 + words.implicitWidth
                    height: 15
                    Rectangle {
                        width: 14
                        height: 14
                        radius: 4
                        color: Files.applyToAll ? Theme.accent : Theme.field
                        border.width: 1
                        border.color: Theme.ink(0x40)
                        KText { anchors.centerIn: parent; visible: Files.applyToAll; text: "✓"; size: 10; lineHeight: 10; color: "#ffffff" }
                    }
                    KText { id: words; x: 20; text: "Apply to All"; size: 12 }
                    MouseArea { anchors.fill: parent; onClicked: Files.applyToAll = !Files.applyToAll }
                }
                Gap { height: 16 }
                Grid {
                    // Side by side; more than two one below the other, the last on top.
                    columns: all.stacked ? 1 : 2
                    columnSpacing: 8
                    rowSpacing: 6
                    bottomPadding: all.stacked ? 6 : 0
                    Repeater {
                        model: all.buttons.length
                        Rectangle {
                            id: button
                            required property int index
                            readonly property int number: all.stacked ? all.buttons.length - 1 - index : index
                            readonly property bool main: number === root.dialog.main
                            readonly property color fill: main ? Theme.accent : Theme.ink(0x14)
                            width: all.stacked || all.buttons.length === 1 ? 260 : 126
                            height: 30
                            radius: 9
                            color: press.pressed ? Qt.tint(fill, "#26000000") : fill
                            KText { anchors.centerIn: parent; text: all.buttons[button.number] ?? ""; size: 13; weight: Font.Medium; color: button.main ? "#ffffff" : Theme.text }
                            MouseArea { id: press; anchors.fill: parent; onClicked: Files.answer(button.number) }
                        }
                    }
                }
            }
        }
    }
}
