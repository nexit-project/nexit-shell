#include "open_with.h"

#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QSaveFile>
#include <QSet>

#include <algorithm>

namespace nexit {

using namespace Qt::StringLiterals;

OpenWith::OpenWith(QString config, QStringList dataDirs, Start start, QObject *parent)
    : QObject(parent), m_config(std::move(config)), m_dataDirs(std::move(dataDirs)), m_start(std::move(start))
{
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] { m_loaded = false; });
}

QString OpenWith::typeOf(const QString &path, bool isDir) const
{
    return isDir ? u"inode/directory"_s : m_types.mimeTypeForFile(path).name();
}

void OpenWith::load()
{
    if (std::exchange(m_loaded, true)) return;
    m_apps.clear();
    m_defaults.clear();
    m_added.clear();
    m_removed.clear();
    QSet<QString> seen;
    for (const auto &base : std::as_const(m_dataDirs)) {
        const QString dir = base + "/applications"_L1;
        if (!QDir(dir).exists()) continue;
        m_watcher.addPath(dir);
        QDirIterator it(dir, {u"*.desktop"_s}, QDir::Files, QDirIterator::Subdirectories | QDirIterator::FollowSymlinks);
        while (it.hasNext()) {
            const QString path = it.next(), id = path.sliced(dir.size() + 1).replace(u'/', u'-');
            // Also one that is Hidden: so a user removes an app of the system.
            if (seen.contains(id)) continue;
            seen.insert(id);
            auto entry = DesktopEntry::read(path);
            if (entry.value(u"Type"_s) != "Application"_L1 || entry.yes(u"Hidden"_s) || !entry.runsHere()) continue;
            const QString icon = entry.value(u"Icon"_s);
            m_apps.push_back({id, entry.text(u"Name"_s), icon.isEmpty() ? u"application-x-executable"_s : icon, entry.list(u"MimeType"_s), std::move(entry)});
        }
    }
    std::ranges::sort(m_apps, {}, [](const OpeningApp &a) { return a.name.toLower(); });
    readChoices(m_config + "/klara-mimeapps.list"_L1);
    readChoices(m_config + "/mimeapps.list"_L1);
    readChoices(u"/etc/xdg/mimeapps.list"_s);
    for (const auto &d : std::as_const(m_dataDirs)) readChoices(d + "/applications/mimeapps.list"_L1);
}

void OpenWith::readChoices(const QString &file)
{
    QFile f(file);
    if (!f.open(QIODevice::ReadOnly)) return;
    QHash<QString, QStringList> *group = nullptr;
    for (const auto &raw : QString::fromUtf8(f.readAll()).split(u'\n')) {
        const QString line = raw.trimmed();
        if (line.startsWith(u'[')) {
            group = line == "[Default Applications]"_L1 ? &m_defaults : line == "[Added Associations]"_L1 ? &m_added : line == "[Removed Associations]"_L1 ? &m_removed : nullptr;
            continue;
        }
        const auto eq = line.indexOf(u'=');
        if (group && eq > 0) (*group)[line.left(eq).trimmed()] += line.sliced(eq + 1).split(u';', Qt::SkipEmptyParts);
    }
}

QStringList OpenWith::lineage(const QString &type) const
{
    const auto t = m_types.mimeTypeForName(type);
    QStringList out{type};
    if (t.isValid()) out << t.name() << t.allAncestors();
    if (type.startsWith("text/"_L1)) out << u"text/plain"_s;
    out.removeDuplicates();
    return out;
}

const OpeningApp *OpenWith::byId(const QString &id) const
{
    const auto it = std::ranges::find(m_apps, id, &OpeningApp::id);
    return it == m_apps.end() ? nullptr : &*it;
}

QList<OpeningApp> OpenWith::appsFor(const QString &type)
{
    load();
    QList<OpeningApp> out;
    const auto add = [&](const OpeningApp *a) {
        if (a && !out.contains(*a)) out << *a;
    };
    const QStringList types = lineage(type);
    for (const auto &t : types)
        for (const auto &id : m_defaults.value(t)) add(byId(id));
    for (const auto &t : types) {
        const QStringList removed = m_removed.value(t);
        for (const auto &id : m_added.value(t))
            if (!removed.contains(id)) add(byId(id));
        for (const auto &a : m_apps)
            if (a.types.contains(t) && !removed.contains(a.id)) add(&a);
    }
    return out;
}

void OpenWith::setDefault(const QString &type, const QString &appId)
{
    load();
    const QString path = m_config + "/mimeapps.list"_L1, entry = type + u'=' + appId + u';';
    QStringList lines;
    if (QFile f(path); f.open(QIODevice::ReadOnly)) lines = QString::fromUtf8(f.readAll()).split(u'\n');
    while (!lines.isEmpty() && lines.last().isEmpty()) lines.removeLast();
    auto group = lines.indexOf(u"[Default Applications]"_s);
    if (group < 0) {
        group = lines.size();
        lines << u"[Default Applications]"_s;
    }
    auto at = group + 1;
    while (at < lines.size() && !lines[at].startsWith(u'[') && !lines[at].startsWith(type + u'=')) ++at;
    if (at < lines.size() && !lines[at].startsWith(u'[')) lines[at] = entry;
    else lines.insert(group + 1, entry);
    QDir().mkpath(m_config);
    QSaveFile f(path);
    if (f.open(QIODevice::WriteOnly) && f.write((lines.join(u'\n') + u'\n').toUtf8()) > 0) f.commit();
    m_defaults[type] = {appId};
}

bool OpenWith::open(const OpeningApp &app, const QStringList &files) const
{
    const auto commands = app.entry.commands(files);
    bool all = !commands.isEmpty();
    for (auto argv : commands) {
        if (app.entry.yes(u"Terminal"_s)) {
            const QStringList terminal = terminalCommand();
            if (terminal.isEmpty()) return false;
            argv = terminal + argv;
        }
        const QString dir = app.entry.value(u"Path"_s);
        all = m_start(argv, !dir.isEmpty() && QDir(dir).exists() ? dir : QDir::homePath()) && all;
    }
    return all;
}

} // namespace nexit
