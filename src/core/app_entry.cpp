#include "app_entry.h"

namespace nexit {

using namespace Qt::StringLiterals;

std::vector<MenuBarMenu> AppEntry::menus() const
{
    std::vector<MenuBarMenu> out{menus::app(name, !persistent, hasSettings)};
    if (programMenus) {
        out.insert(out.end(), programMenus->begin(), programMenus->end());
    } else {
        out.insert(out.end(), {fileMenu, editMenu, viewMenu});
        out.insert(out.end(), extraMenus.begin(), extraMenus.end());
    }
    out.push_back(menus::window());
    out.push_back(menus::help());
    return out;
}

std::vector<AppEntry> demoCatalog()
{
    return {
        {.id = kFilesAppId, .name = u"Klara Files"_s, .iconName = u"system-file-manager"_s, .persistent = true},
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
        {.id = u"skal"_s, .name = u"Skal"_s, .iconName = u"utilities-terminal"_s},
        {.id = kSettingsAppId, .name = u"Klara Settings"_s, .iconName = u"org.gnome.Settings"_s,
         .about = u"Accounts, the lock screen, the wallpaper and the menu bar."_s, .fileMenu = menus::fileClose()},
    };
}

QStringList demoPinned()
{
    return {kFilesAppId, kLauncherAppId, u"browser"_s, u"messages"_s, u"mail"_s, u"maps"_s, u"photos"_s, u"calls"_s, u"calendar"_s,
            u"contacts"_s, u"reminders"_s, u"notes"_s, u"music"_s, u"impress"_s, u"calc"_s, u"writer"_s, u"store"_s, u"skal"_s, kSettingsAppId};
}

} // namespace nexit
