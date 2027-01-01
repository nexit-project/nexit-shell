#include "menu.h"

#include <QVariantMap>

namespace nexit {

using namespace Qt::StringLiterals;

namespace {
template<class... Ts> struct Overloaded : Ts... { using Ts::operator()...; };
constexpr MenuDivider kLine{};
} // namespace

QVariantList toVariant(const std::vector<MenuEntry> &items)
{
    QVariantList out;
    for (const auto &e : items) {
        out << std::visit(Overloaded{
            [](const MenuAction &a) {
                return QVariantMap{{u"type"_s, u"action"_s}, {u"id"_s, a.id}, {u"label"_s, a.label}, {u"shortcut"_s, a.shortcut},
                                   {u"enabled"_s, a.enabled}, {u"checked"_s, a.checked}};
            },
            [](const MenuDivider &) { return QVariantMap{{u"type"_s, u"divider"_s}, {u"enabled"_s, false}}; },
            [](const MenuSub &s) {
                return QVariantMap{{u"type"_s, u"sub"_s}, {u"id"_s, s.id}, {u"label"_s, s.label}, {u"enabled"_s, s.enabled},
                                   {u"items"_s, toVariant(s.items)}};
            },
        }, e);
    }
    return out;
}

QVariantList toVariant(const std::vector<MenuBarMenu> &menus)
{
    QVariantList out;
    for (const auto &m : menus) out << QVariantMap{{u"title"_s, m.title}, {u"items"_s, toVariant(m.items)}};
    return out;
}

namespace menus {

MenuBarMenu system(bool hasStore)
{
    return {u"Klara"_s, {
        MenuAction{u"about_klara"_s, u"About Klara"_s},
        kLine,
        MenuAction{u"search"_s, u"Search…"_s, u"Super+S"_s},
        MenuAction{u"clipboard"_s, u"Clipboard History…"_s, u"Shift+Super+V"_s},
        MenuAction{u"klara_settings"_s, u"Klara Settings…"_s},
        MenuAction{u"pod_store"_s, u"Pod Store…"_s, {}, hasStore},
        kLine,
        MenuAction{u"force_quit"_s, u"Force Quit…"_s, u"Alt+Super+Esc"_s},
        kLine,
        MenuAction{u"sleep"_s, u"Sleep"_s},
        MenuAction{u"restart"_s, u"Restart…"_s},
        MenuAction{u"shutdown"_s, u"Shut Down…"_s},
        kLine,
        MenuAction{u"lock"_s, u"Lock Screen"_s, u"Ctrl+Super+Q"_s},
        MenuAction{u"logout"_s, u"Log Out…"_s, u"Shift+Super+Q"_s},
    }};
}

MenuBarMenu app(const QString &name, bool canQuit, bool hasSettings)
{
    MenuBarMenu m{name, {MenuAction{u"about"_s, u"About "_s + name}, kLine}};
    if (hasSettings) {
        m.items.emplace_back(MenuAction{u"settings"_s, u"Settings…"_s, u"Ctrl+,"_s});
        m.items.emplace_back(kLine);
    }
    m.items.emplace_back(MenuAction{u"hide"_s, u"Hide "_s + name, u"Super+H"_s});
    m.items.emplace_back(MenuAction{u"hide_others"_s, u"Hide Others"_s, u"Alt+Super+H"_s});
    m.items.emplace_back(MenuAction{u"show_all"_s, u"Show All"_s});
    m.items.emplace_back(kLine);
    m.items.emplace_back(MenuAction{u"quit"_s, u"Quit "_s + name, u"Super+Q"_s, canQuit});
    return m;
}

MenuBarMenu file()
{
    return {u"File"_s, {MenuAction{u"new_window"_s, u"New Window"_s}, MenuAction{u"close_window"_s, u"Close Window"_s}}};
}

MenuBarMenu edit()
{
    return {u"Edit"_s, {
        MenuAction{u"undo"_s, u"Undo"_s, u"Ctrl+Z"_s},
        MenuAction{u"redo"_s, u"Redo"_s, u"Ctrl+Shift+Z"_s},
        kLine,
        MenuAction{u"cut"_s, u"Cut"_s, u"Ctrl+X"_s},
        MenuAction{u"copy"_s, u"Copy"_s, u"Ctrl+C"_s},
        MenuAction{u"paste"_s, u"Paste"_s, u"Ctrl+V"_s},
        MenuAction{u"select_all"_s, u"Select All"_s, u"Ctrl+A"_s},
    }};
}

MenuBarMenu fileClose() { return {u"File"_s, {MenuAction{u"close_window"_s, u"Close Window"_s, u"Ctrl+W"_s}}}; }

MenuBarMenu view()
{
    return {u"View"_s, {MenuAction{u"enter_fullscreen"_s, u"Enter Full Screen"_s, u"Ctrl+Super+F"_s}}};
}

MenuBarMenu filesFile()
{
    return {u"File"_s, {
        MenuAction{u"new_window"_s, u"New Window"_s, u"Ctrl+N"_s},
        MenuAction{u"new_folder"_s, u"New Folder"_s, u"Ctrl+Shift+N"_s},
        MenuAction{u"new_document"_s, u"New Document"_s},
        MenuAction{u"open"_s, u"Open"_s, u"Ctrl+O"_s},
        MenuAction{u"open_terminal"_s, u"Open in Terminal"_s},
        MenuAction{u"close_window"_s, u"Close Window"_s, u"Ctrl+W"_s},
        kLine,
        MenuAction{u"properties"_s, u"Properties"_s, u"Ctrl+I"_s},
        MenuAction{u"rename"_s, u"Rename"_s, u"F2"_s},
        kLine,
        MenuAction{u"compress"_s, u"Compress"_s},
        MenuAction{u"duplicate"_s, u"Duplicate"_s, u"Ctrl+D"_s},
        MenuAction{u"create_link"_s, u"Create Link"_s},
        MenuAction{u"preview"_s, u"Preview"_s, u"Ctrl+Y"_s},
        kLine,
        MenuAction{u"move_to_trash"_s, u"Move to Trash"_s, u"Delete"_s},
        MenuAction{u"restore_from_trash"_s, u"Restore"_s},
        MenuAction{u"empty_trash"_s, u"Empty Trash…"_s, u"Ctrl+Shift+Backspace"_s},
        kLine,
        MenuAction{u"find"_s, u"Find"_s, u"Ctrl+F"_s},
    }};
}

MenuBarMenu filesEdit()
{
    return {u"Edit"_s, {
        MenuAction{u"undo"_s, u"Undo"_s, u"Ctrl+Z"_s},
        MenuAction{u"redo"_s, u"Redo"_s, u"Ctrl+Shift+Z"_s},
        kLine,
        MenuAction{u"cut"_s, u"Cut"_s, u"Ctrl+X"_s},
        MenuAction{u"copy"_s, u"Copy"_s, u"Ctrl+C"_s},
        MenuAction{u"paste"_s, u"Paste Item"_s, u"Ctrl+V"_s},
        MenuAction{u"move_here"_s, u"Move Item Here"_s, u"Ctrl+Alt+V"_s},
        MenuAction{u"copy_path"_s, u"Copy Path"_s, u"Ctrl+Alt+C"_s},
        MenuAction{u"select_all"_s, u"Select All"_s, u"Ctrl+A"_s},
    }};
}

MenuBarMenu filesView()
{
    return {u"View"_s, {
        MenuAction{u"view_icons"_s, u"as Icons"_s, u"Ctrl+1"_s},
        MenuAction{u"view_list"_s, u"as List"_s, u"Ctrl+2"_s},
        MenuAction{u"view_columns"_s, u"as Columns"_s, u"Ctrl+3"_s},
        MenuAction{u"view_gallery"_s, u"as Gallery"_s, u"Ctrl+4"_s},
        kLine,
        MenuAction{u"sort_name"_s, u"Sort by Name"_s},
        MenuAction{u"sort_kind"_s, u"Sort by Kind"_s},
        MenuAction{u"sort_modified"_s, u"Sort by Date Modified"_s},
        MenuAction{u"sort_size"_s, u"Sort by Size"_s},
        MenuAction{u"arrange_icons"_s, u"Arrange Icons"_s},
        kLine,
        MenuAction{u"show_hidden"_s, u"Show Hidden Files"_s, u"Ctrl+Shift+."_s},
        MenuAction{u"toggle_sidebar"_s, u"Show or Hide Sidebar"_s, u"Ctrl+Super+S"_s},
        kLine,
        MenuAction{u"enter_fullscreen"_s, u"Enter Full Screen"_s, u"Ctrl+Super+F"_s},
    }};
}

MenuBarMenu go()
{
    return {u"Go"_s, {
        MenuAction{u"go_back"_s, u"Back"_s, u"Ctrl+["_s},
        MenuAction{u"go_forward"_s, u"Forward"_s, u"Ctrl+]"_s},
        MenuAction{u"go_parent"_s, u"Parent Folder"_s, u"Alt+Up"_s},
        kLine,
        MenuAction{u"go_recents"_s, u"Recents"_s, u"Ctrl+Shift+F"_s},
        MenuAction{u"go_documents"_s, u"Documents"_s, u"Ctrl+Shift+O"_s},
        MenuAction{u"go_desktop"_s, u"Desktop"_s, u"Ctrl+Shift+D"_s},
        MenuAction{u"go_downloads"_s, u"Downloads"_s, u"Ctrl+Shift+L"_s},
        MenuAction{u"go_home"_s, u"Home"_s, u"Ctrl+Shift+H"_s},
        MenuAction{u"go_computer"_s, u"Computer"_s, u"Ctrl+Shift+C"_s},
        MenuAction{u"go_applications"_s, u"Applications"_s, u"Ctrl+Shift+A"_s},
        MenuAction{u"go_trash"_s, u"Trash"_s},
    }};
}

MenuBarMenu window()
{
    return {u"Window"_s, {
        MenuAction{u"minimize"_s, u"Minimize"_s, u"Super+M"_s},
        MenuAction{u"zoom"_s, u"Zoom"_s},
        MenuAction{u"snap_left"_s, u"Left Half"_s, u"Super+Left"_s},
        MenuAction{u"snap_right"_s, u"Right Half"_s, u"Super+Right"_s},
        kLine,
        MenuAction{u"bring_all_to_front"_s, u"Bring All to Front"_s},
    }};
}

MenuBarMenu help() { return {u"Help"_s, {MenuAction{u"help"_s, u"Klara Help"_s}}}; }

} // namespace menus
} // namespace nexit
