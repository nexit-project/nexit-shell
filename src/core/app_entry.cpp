#include "app_entry.h"

namespace nexit {

using namespace Qt::StringLiterals;

std::vector<MenuBarMenu> AppEntry::menus() const
{
    std::vector<MenuBarMenu> out{menus::app(name, !persistent, hasSettings), fileMenu, editMenu, viewMenu};
    out.insert(out.end(), extraMenus.begin(), extraMenus.end());
    out.push_back(menus::window());
    out.push_back(menus::help());
    return out;
}

namespace {
constexpr MenuDivider kLine{};

AppEntry skal()
{
    return {
        .id = kSkalAppId, .name = u"Skal"_s, .iconName = u"utilities-terminal"_s, .hasSettings = true,
        .about = u"The terminal: tabs, panes, search and profiles."_s,
        .fileMenu = {u"Shell"_s, {
            MenuAction{u"new_window"_s, u"New Window"_s, u"Ctrl+Shift+N"_s},
            MenuAction{u"new_tab"_s, u"New Tab"_s, u"Ctrl+Shift+T"_s},
            kLine,
            MenuAction{u"split_right"_s, u"Split Right"_s, u"Ctrl+Shift+E"_s},
            MenuAction{u"split_down"_s, u"Split Down"_s, u"Ctrl+Shift+O"_s},
            kLine,
            MenuAction{u"close_pane"_s, u"Close"_s, u"Ctrl+Shift+W"_s},
            MenuAction{u"close_window"_s, u"Close Window"_s, u"Ctrl+Shift+Q"_s},
        }},
        .editMenu = {u"Edit"_s, {
            MenuAction{u"copy"_s, u"Copy"_s, u"Ctrl+Shift+C"_s},
            MenuAction{u"paste"_s, u"Paste"_s, u"Ctrl+Shift+V"_s},
            MenuAction{u"select_all"_s, u"Select All"_s, u"Ctrl+Shift+A"_s},
            kLine,
            MenuAction{u"find"_s, u"Find…"_s, u"Ctrl+Shift+F"_s},
            MenuAction{u"find_next"_s, u"Find Next"_s, u"Ctrl+Shift+G"_s},
            MenuAction{u"find_previous"_s, u"Find Previous"_s, u"Ctrl+Shift+H"_s},
            kLine,
            MenuAction{u"clear"_s, u"Clear to Start"_s, u"Ctrl+Shift+K"_s},
        }},
        .viewMenu = {u"View"_s, {
            MenuAction{u"font_default"_s, u"Default Font Size"_s, u"Ctrl+0"_s},
            MenuAction{u"font_bigger"_s, u"Bigger"_s, u"Ctrl++"_s},
            MenuAction{u"font_smaller"_s, u"Smaller"_s, u"Ctrl+-"_s},
            kLine,
            MenuAction{u"next_tab"_s, u"Show Next Tab"_s, u"Ctrl+Tab"_s},
            MenuAction{u"previous_tab"_s, u"Show Previous Tab"_s, u"Ctrl+Shift+Tab"_s},
            MenuAction{u"next_pane"_s, u"Select Next Pane"_s, u"Ctrl+Shift+]"_s},
            MenuAction{u"previous_pane"_s, u"Select Previous Pane"_s, u"Ctrl+Shift+["_s},
            kLine,
            MenuAction{u"enter_fullscreen"_s, u"Enter Full Screen"_s, u"Ctrl+Super+F"_s},
        }},
        .windowSize = QSizeF(720, 480),
    };
}
} // namespace

std::vector<AppEntry> demoCatalog()
{
    return {
        {.id = kFilesAppId, .name = u"Klara Files"_s, .iconName = u"system-file-manager"_s, .persistent = true, .hasSettings = true,
         .about = u"Files, folders and the desktop."_s, .fileMenu = menus::filesFile(), .editMenu = menus::filesEdit(),
         .viewMenu = menus::filesView(), .extraMenus = {menus::go()}},
        {.id = kLauncherAppId, .name = u"Apps"_s, .iconName = u"appgrid"_s},
        {.id = u"browser"_s, .name = u"Browser"_s, .iconName = u"org.gnome.Epiphany"_s},
        {.id = u"messages"_s, .name = u"Messages"_s, .iconName = u"internet-chat"_s},
        {.id = u"mail"_s, .name = u"Mail"_s, .iconName = u"internet-mail"_s},
        {.id = u"maps"_s, .name = u"Maps"_s, .iconName = u"maps"_s},
        {.id = u"photos"_s, .name = u"Photos"_s, .iconName = u"org.gnome.Photos"_s},
        {.id = u"calls"_s, .name = u"Calls"_s, .iconName = u"org.gnome.Calls"_s},
        {.id = u"calendar"_s, .name = u"Calendar"_s, .iconName = u"office-calendar"_s},
        {.id = u"contacts"_s, .name = u"Contacts"_s, .iconName = u"gnome-contacts"_s},
        {.id = u"reminders"_s, .name = u"Reminders"_s, .iconName = u"gnome-todo"_s},
        {.id = u"notes"_s, .name = u"Notes"_s, .iconName = u"org.gnome.Notes"_s},
        {.id = u"music"_s, .name = u"Music"_s, .iconName = u"gnome-music"_s},
        {.id = u"impress"_s, .name = u"Presentations"_s, .iconName = u"libreoffice-impress"_s},
        {.id = u"calc"_s, .name = u"Spreadsheets"_s, .iconName = u"libreoffice-calc"_s},
        {.id = u"writer"_s, .name = u"Documents"_s, .iconName = u"libreoffice-writer"_s},
        {.id = u"store"_s, .name = u"Pod Store"_s, .iconName = u"org.gnome.Software"_s},
        skal(),
        {.id = kSettingsAppId, .name = u"Klara Settings"_s, .iconName = u"org.gnome.Settings"_s,
         .about = u"Accounts, the lock screen, the wallpaper and the menu bar."_s, .fileMenu = menus::fileClose()},
    };
}

QStringList demoPinned()
{
    return {kFilesAppId, kLauncherAppId, u"browser"_s, u"messages"_s, u"mail"_s, u"maps"_s, u"photos"_s, u"calls"_s, u"calendar"_s,
            u"contacts"_s, u"reminders"_s, u"notes"_s, u"music"_s, u"impress"_s, u"calc"_s, u"writer"_s, u"store"_s, kSkalAppId, kSettingsAppId};
}

} // namespace nexit
