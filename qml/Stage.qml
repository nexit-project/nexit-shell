pragma Singleton
import QtQuick

// What independent parts of the desktop must know of each other.
QtObject {
    property Item scene        // wallpaper, windows and app grid: behind Pane and Dock
    property Item desktop      // all of that with Pane and Dock: behind menus and panels
    property Item softWallpaper
    property Item clearWallpaper
    property Item dock
    property Item menus        // the layer that shows glass menus

    property FilesCarrier carrier // of the files that are dragged

    // Two presses on the same thing, in time and in place.
    property var _press: ({what: "", time: 0, at: Qt.point(0, 0)})
    function isDoubleClick(what: string, at: point): bool {
        const p = _press, now = Date.now();
        const twice = p.what === what && now - p.time < 450 && Math.hypot(at.x - p.at.x, at.y - p.at.y) < 6;
        _press = {what: twice ? "" : what, time: now, at};
        return twice;
    }

    // For what is selected in a window of Klara Files (null: on the desktop), or
    // for the folder itself.
    function openFilesMenu(win: FilesWindow, background: bool, at: point) {
        menus.open({
            items: Files.contextMenu(win, background),
            anchor: at,
            done: id => {
                if (id === "open_with")
                    menus.open({items: Files.openWithMenu(), anchor: at, done: app => { if (app) Files.contextAction(app); }});
                else if (id)
                    Files.contextAction(id);
            }
        });
    }

    // The keyboard leaves a text field that the press at `at` is not in.
    function leaveField(at: point) {
        const field = desktop.Window.activeFocusItem;
        if (!(field instanceof TextInput) || !desktop.contains(desktop.mapFromItem(field, 0, 0)))
            return;
        if (!field.contains(field.mapFromItem(null, at.x, at.y)))
            desktop.forceActiveFocus();
    }

    // Small pictures of windows, for their tiles in the Dock and the
    // Workspaces bar.
    property var pictures: ({})
    function putPicture(id: int, result: var) {
        pictures[id] = result;
        picturesChanged();
    }
    function dropPicture(id: int) {
        delete pictures[id];
        picturesChanged();
    }

    // Tiles whose window is flying into or out of them; the Dock hides them.
    property var inFlight: ({})
    function setInFlight(key: string, flying: bool) {
        if (flying === !!inFlight[key])
            return;
        if (flying)
            inFlight[key] = true;
        else
            delete inFlight[key];
        inFlightChanged();
    }
}
