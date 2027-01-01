#include "search.h"

#include "core/match.h"
#include "core/task.h"

#include <QMimeDatabase>

#include <array>

namespace nexit {

using namespace Qt::StringLiterals;

namespace {
Search *s_instance = nullptr;

/// The best of them, those of equal rank in the order given.
template<class T, class Rank> std::vector<T> best(const std::vector<T> &items, int most, Rank rank)
{
    std::array<std::vector<const T *>, kNoMatch> by;
    for (const auto &i : items)
        if (const int r = rank(i); r < kNoMatch && by[r].size() < std::size_t(most)) by[r].push_back(&i);
    std::vector<T> out;
    for (const auto &some : by)
        for (const auto *i : some)
            if (out.size() < std::size_t(most)) out.push_back(*i);
    return out;
}
} // namespace

// MARK: names of files

void FileIndex::refresh()
{
    if (m_reading || (m_age.isValid() && m_age.durationElapsed() < maxAge)) return;
    m_reading = true;
    [](FileIndex *self) -> Task<> {
        auto files = co_await Background(self, [root = self->m_root] { return read(root); });
        self->m_files = std::move(files);
        self->m_reading = false;
        self->m_known = true;
        self->m_age.start();
        emit self->changed();
    }(this).detach();
}

std::vector<FileIndex::Found> FileIndex::search(const QString &query, int most) const
{
    return best(m_files, most, [&](const Found &f) { return matchRank(f.lower, query); });
}

std::vector<FileIndex::Found> FileIndex::read(const QString &root, int most)
{
    static const QStringList skipped{u"node_modules"_s, u"__pycache__"_s};
    std::vector<Found> out;
    QStringList level{root};
    while (!level.isEmpty()) {
        QStringList next;
        for (const auto &dir : std::as_const(level)) {
            std::vector<Found> here;
            for (const auto &i : QDir(dir).entryInfoList(QDir::AllEntries | QDir::NoDotAndDotDot, QDir::NoSort)) {
                const QString name = i.fileName();
                if (name.endsWith(u'~') || skipped.contains(name)) continue;
                here.push_back({i.filePath(), name, name.toLower(), i.isDir() && !i.isSymLink()});
            }
            std::ranges::sort(here, {}, &Found::lower);
            for (auto &f : here) {
                if (out.size() >= std::size_t(most)) return out;
                if (f.isDir) next << f.path;
                out.push_back(std::move(f));
            }
        }
        level = std::move(next);
    }
    return out;
}

// MARK: the search

Search::Search(ShellController *shell, const QString &root, QObject *parent) : QObject(parent), m_shell(shell), m_files(root)
{
    s_instance = this;
    connect(&m_files, &FileIndex::changed, this, &Search::filesChanged);
}

Search::~Search()
{
    m_shell->setModal(this, false);
    if (s_instance == this) s_instance = nullptr;
}

Search *Search::create(QQmlEngine *, QJSEngine *)
{
    QQmlEngine::setObjectOwnership(s_instance, QQmlEngine::CppOwnership);
    return s_instance;
}

void Search::show()
{
    if (m_open) return;
    m_open = true;
    m_shell->setAppGrid(false);
    m_shell->dismissSpread();
    m_shell->setModal(this, true);
    m_files.refresh();
    emit filesChanged();
    emit openChanged();
}

void Search::close()
{
    if (!m_open) return;
    m_open = false;
    m_shell->setModal(this, false);
    emit openChanged();
}

QVariantList Search::find(const QString &query) const
{
    const QString q = query.simplified().toLower();
    QVariantList out;
    if (q.isEmpty()) return out;
    const auto add = [&](const QString &group, const QString &kind, const QString &id, const QString &icon, const QString &name, const QString &where) {
        out << QVariantMap{{u"group"_s, group}, {u"kind"_s, kind}, {u"id"_s, id}, {u"icon"_s, icon}, {u"name"_s, name}, {u"where"_s, where}};
    };
    for (const auto apps = m_shell->searchApps(q).mid(0, 5); const auto &a : apps) {
        const auto app = a.toMap();
        add(u"Apps"_s, u"app"_s, app[u"id"_s].toString(), app[u"iconName"_s].toString(), app[u"name"_s].toString(), {});
    }
    for (const auto &s : best(settings, 4, [&](const Setting &i) {
             const int r = matchRank(i.label.toLower(), q);
             return r < kNoMatch ? r : matchRank((i.label + u' ' + i.keywords).toLower(), q) < kNoMatch ? 3 : kNoMatch;
         }))
        add(u"Settings"_s, u"setting"_s, s.id, s.icon, s.label, {});
    const QMimeDatabase types;
    for (const auto &f : m_files.search(q, 12)) {
        QString dir = f.path.chopped(f.name.size() + 1);
        if (dir.startsWith(m_files.root())) dir = u'~' + dir.mid(m_files.root().size());
        add(u"Files"_s, u"file"_s, f.path, f.isDir ? u"folder"_s : types.mimeTypeForFile(f.name, QMimeDatabase::MatchExtension).genericIconName(), f.name, dir);
    }
    return out;
}

void Search::choose(const QVariantMap &item, bool reveal)
{
    close();
    const QString kind = item[u"kind"_s].toString(), id = item[u"id"_s].toString();
    if (kind == "app"_L1) m_shell->activate(id);
    else if (kind == "setting"_L1 && onSetting) onSetting(id);
    else if (kind == "file"_L1 && onFile) onFile(id, reveal);
}

} // namespace nexit
