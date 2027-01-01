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
