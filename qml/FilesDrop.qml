import QtQuick

// Files can be dropped here, into the folder `dir`.
DropArea {
    id: root

    property string dir
    property bool own: false // what happens then is up to `onDropped`
    readonly property bool over: containsDrag

    onEntered: drag => drag.accepted = Files.accepts(Stage.carrier.paths, dir)
    onDropped: if (!own) Files.drop(Stage.carrier.paths, dir, Stage.carrier.copying)
}
