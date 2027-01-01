#pragma once

#include "menu.h"

#include <QSizeF>
#include <QStringList>

#include <optional>
#include <vector>

namespace nexit {

/// The file manager. It is always running and cannot be quit: it is the
/// fallback focus context of the desktop.
inline const QString kFilesAppId = QStringLiteral("files");
/// The Dock icon that opens the grid of all apps; not a real app.
inline const QString kLauncherAppId = QStringLiteral("launcher");
inline const QString kSettingsAppId = QStringLiteral("settings");

/// An installed application, as the Dock and Pane see it.
struct AppEntry {
    QString id;
    QString name;
    QString iconName; ///< Freedesktop icon name.
    bool persistent = false;
    bool hasSettings = false;
    QString about; ///< One line for the About panel; set for Klara's own apps.
    MenuBarMenu fileMenu = menus::file();
    MenuBarMenu editMenu = menus::edit();
    MenuBarMenu viewMenu = menus::view();
    std::vector<MenuBarMenu> extraMenus; ///< Between `View` and `Window`.
    std::optional<QSizeF> windowSize;
    QString keywords;

    /// For a program of its own process; empty for what the shell draws.
    QStringList exec;
    QString windowClass; ///< The app id of its windows, if not `id`.
    QString workingDir;
    bool terminal = false; ///< Copy and Paste have other keys there.
    /// What the program itself gave us between its own menu and `Window`.
    std::optional<std::vector<MenuBarMenu>> programMenus;

    /// `AppName File Edit View [extra…] Window Help`
    [[nodiscard]] std::vector<MenuBarMenu> menus() const;
};

/// For running in a window of another desktop.
std::vector<AppEntry> demoCatalog();
QStringList demoPinned();

} // namespace nexit
