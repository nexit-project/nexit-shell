#include "desktop_apps.h"

#include "core/desktop_entry.h"

#include <QDirIterator>
#include <QSet>

#include <algorithm>
#include <ranges>

namespace nexit {

using namespace Qt::StringLiterals;

std::vector<AppEntry> installedApps()
{
    std::vector<AppEntry> out;
    QSet<QString> seen;
    for (const auto &base : dataDirs()) {
        const QString dir = base + "/applications"_L1;
        QDirIterator it(dir, {u"*.desktop"_s}, QDir::Files, QDirIterator::Subdirectories);
        while (it.hasNext()) {
            const QString path = it.next();
            const QString id = path.sliced(dir.size() + 1).chopped(8).replace(u'/', u'-');
            if (seen.contains(id)) continue; // a folder before this one has it
            seen.insert(id);
            const auto entry = DesktopEntry::read(path);
            if (entry.value(u"Type"_s) != "Application"_L1 || entry.yes(u"NoDisplay"_s) || entry.yes(u"Hidden"_s) || !entry.runsHere()) continue;
            QStringList exec = entry.commands().value(0);
            if (exec.isEmpty()) continue;
            if (entry.yes(u"Terminal"_s)) {
                const QStringList terminal = terminalCommand();
                if (terminal.isEmpty()) continue;
                exec = terminal + exec;
            }
            AppEntry a;
            a.id = id;
            a.name = entry.text(u"Name"_s);
            a.iconName = entry.value(u"Icon"_s);
            a.exec = exec;
            a.windowClass = entry.value(u"StartupWMClass"_s);
            a.workingDir = entry.value(u"Path"_s);
            a.terminal = entry.list(u"Categories"_s).contains(u"TerminalEmulator"_s);
            if (entry.yes(u"X-Klara-Menus"_s)) a.about = entry.text(u"Comment"_s);
            a.persistent = id == kFilesAppId; // the desktop is part of it
            a.keywords = QStringList{entry.text(u"GenericName"_s), entry.text(u"Keywords"_s), entry.value(u"Categories"_s)}.join(u' ').replace(u';', u' ').simplified();
            out.push_back(std::move(a));
        }
    }
    std::ranges::sort(out, {}, [](const AppEntry &a) { return a.name.toLower(); });
    return out;
}

std::vector<AppEntry> klaraCatalog()
{
    std::vector<AppEntry> out;
    auto installed = installedApps();
    for (auto &a : demoCatalog())
        if (!std::ranges::contains(installed, a.id, &AppEntry::id) && (a.id == kFilesAppId || !a.about.isEmpty() || a.id == kLauncherAppId)) out.push_back(std::move(a));
    std::ranges::move(installed, std::back_inserter(out));
    return out;
}

QStringList klaraPinned(const std::vector<AppEntry> &catalog)
{
    QStringList out{kFilesAppId, kLauncherAppId};
    // First those made for this desktop.
    const auto ours = [](const AppEntry &a) { return !a.exec.isEmpty() && !a.about.isEmpty(); };
    for (const auto &a : catalog | std::views::filter(ours))
        if (a.id != kFilesAppId) out << a.id;
    for (const auto &a : catalog | std::views::filter([&](const AppEntry &a) { return !a.exec.isEmpty() && !ours(a); }) | std::views::take(10)) out << a.id;
    return out << kSettingsAppId;
}

} // namespace nexit
