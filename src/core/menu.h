#pragma once

#include <QString>
#include <QVariantList>

#include <variant>
#include <vector>

namespace nexit {

/// A selectable menu item. `id` is what gets dispatched to the shell.
struct MenuAction {
    QString id;
    QString label;
    QString shortcut; ///< Display string, e.g. `Ctrl+Shift+Z`.
    bool enabled = true;
    bool checked = false;
};

struct MenuDivider {};

/// How an item is at the moment.
struct MenuItemState {
    bool enabled = true;
    bool checked = false;
    QString label; ///< Empty: as always.
};

struct MenuSub;
using MenuEntry = std::variant<MenuAction, MenuDivider, MenuSub>;

/// An entry that opens another menu beside it.
struct MenuSub {
    QString id;
    QString label;
    std::vector<MenuEntry> items;
    bool enabled = true;
};

/// A top-level menu in the Pane (e.g. `File`).
struct MenuBarMenu {
    QString title;
    std::vector<MenuEntry> items;
};

/// For QML: a list of maps with `type` action, divider or sub.
QVariantList toVariant(const std::vector<MenuEntry> &items);
QVariantList toVariant(const std::vector<MenuBarMenu> &menus);

/// Menus every app gets unless it provides its own.
namespace menus {
/// The menu behind the logo (left-most in the Pane).
MenuBarMenu system(bool hasStore);
MenuBarMenu app(const QString &name, bool canQuit, bool hasSettings);
MenuBarMenu file();
MenuBarMenu edit();
MenuBarMenu fileClose();
MenuBarMenu view();
MenuBarMenu filesFile();
MenuBarMenu filesEdit();
MenuBarMenu filesView();
MenuBarMenu go();
MenuBarMenu window();
MenuBarMenu help();
} // namespace menus

} // namespace nexit
