#include "files_window.h"

#include "file_ops.h"

#include <QElapsedTimer>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMetaEnum>
#include <QQmlEngine>
#include <QStorageInfo>

#include <algorithm>
#include <deque>

namespace nexit {

using namespace Qt::StringLiterals;
using namespace std::chrono_literals;

// ── columns ─────────────────────────────────────────────────────────────────

void ColumnList::truncate(int n)
{
    if (n >= count()) return;
    beginRemoveRows({}, n, count() - 1);
    while (count() > n) {
        columns.back().release()->deleteLater(); // its view goes first
        columns.pop_back();
    }
    endRemoveRows();
    emit countChanged();
}

void ColumnList::append(std::unique_ptr<FilesColumn> column)
{
    QQmlEngine::setObjectOwnership(column.get(), QQmlEngine::CppOwnership);
    beginInsertRows({}, count(), count());
    columns.push_back(std::move(column));
    endInsertRows();
    emit countChanged();
}

QVariant ColumnList::data(const QModelIndex &index, int) const
{
    return checkIndex(index, CheckIndexOption::IndexIsValid) ? QVariant::fromValue(columns[index.row()].get()) : QVariant();
}

// ── the window ──────────────────────────────────────────────────────────────

FilesWindow::Look FilesWindow::Look::read(const QString &file)
{
    Look out;
    QFile f(file);
    if (!f.open(QIODevice::ReadOnly)) return out;
    const auto json = QJsonDocument::fromJson(f.readAll()).object();
    const auto choice = [&]<class E>(const QString &key, E &value) {
        const auto names = QMetaEnum::fromType<E>();
        for (int i = 0; i < names.keyCount(); ++i)
            if (json[key].toString().compare(QLatin1String(names.key(i)), Qt::CaseInsensitive) == 0) value = static_cast<E>(names.value(i));
    };
    choice(u"view"_s, out.view);
    choice(u"sort"_s, out.sort);
    out.hidden = json["show_hidden"_L1].toBool();
    return out;
}

FilesWindow::FilesWindow(const Places &places, QString path, const Look &look, QObject *parent)
    : QObject(parent), m_places(places), m_path(std::move(path)), m_view(look.view), m_sort(look.sort), m_hidden(look.hidden)
{
    QQmlEngine::setObjectOwnership(&m_entries, QQmlEngine::CppOwnership);
    QQmlEngine::setObjectOwnership(&m_columns, QQmlEngine::CppOwnership);
    m_settle.setSingleShot(true);
    connect(&m_settle, &QTimer::timeout, this, &FilesWindow::reload);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] {
        if (!m_settle.isActive()) m_settle.start(250ms);
    });
    startColumns(m_path);
}

FilesWindow::~FilesWindow() { stopSearch(); }

QString FilesWindow::title() const
{
    return isSearching() ? u"Searching “%1”"_s.arg(m_places.titleOf(m_path)) : m_places.titleOf(m_path);
}

QVariantList FilesWindow::crumbs() const
{
    QVariantList out;
    for (QString p = m_path;; p = FileOps::parentOf(p)) {
        FileEntry e;
        e.name = FileOps::nameOf(p);
        e.isDir = true;
        out.prepend(QVariantMap{{u"path"_s, p}, {u"title"_s, m_places.titleOf(p)}, {u"icon"_s, p == "/"_L1 ? Places::icon(Place::Computer) : e.iconName()}});
        if (p == "/"_L1) return out;
    }
}

QString FilesWindow::status() const
{
    const int n = m_entries.count();
    const auto selected = m_selection.paths.size();
    QString out = selected > 0 ? u"%1 of %2 selected"_s.arg(selected).arg(n) : u"%1 %2"_s.arg(n).arg(n == 1 ? u"item"_s : u"items"_s);
    if (m_free >= 0) out += u", "_s + formatSize(m_free) + u" available"_s;
    return out;
}

FileList FilesWindow::here() const { return isSearching() ? m_results : m_cache.value(m_path); }

FileList FilesWindow::selected() const
{
    if (m_view != Columns) return m_selection.of(m_entries.entries());
    FileList out;
    for (const auto &c : m_columns.columns) out << m_selection.of(c->entries()->entries());
    return out;
}

QVariant FilesWindow::shown() const
{
    const auto list = selected();
    if (m_view == Columns) return list.size() == 1 && !list.first().isDir ? QVariant::fromValue(list.first()) : QVariant();
    if (!list.isEmpty()) return QVariant::fromValue(list.last());
    return m_entries.count() ? QVariant::fromValue(m_entries.entries().first()) : QVariant();
}

FileList FilesWindow::sortedList(const FileList &list) const
{
    if (!m_shows) return sorted(list, static_cast<FileSort>(m_sort), m_ascending);
    FileList shown;
    std::ranges::copy_if(list, std::back_inserter(shown), m_shows);
    return sorted(shown, static_cast<FileSort>(m_sort), m_ascending);
}

void FilesWindow::choose(std::function<bool(const FileEntry &)> shows, bool many)
{
    m_shows = std::move(shows);
    m_many = many;
}

void FilesWindow::refilter()
{
    for (const auto &c : m_columns.columns) sortColumn(*c);
    m_entries.set(sortedList(here()));
    m_selection.paths.removeIf([&](const QString &p) {
        return !m_entries.has(p) && std::ranges::none_of(m_columns.columns, [&](const auto &c) { return c->entries()->has(p); });
    });
    update();
}

/// Everything that is shown follows from what is known.
void FilesWindow::update()
{
    m_entries.set(sortedList(here()));
    if (m_view == Gallery && m_selection.paths.isEmpty() && m_entries.count()) m_selection.only(m_entries.entries().first().path);
    selectionChanged();
}

void FilesWindow::sortColumn(FilesColumn &column)
{
    column.loading = !m_cache.contains(column.path());
    column.entries()->set(sortedList(m_cache.value(column.path())));
}

void FilesWindow::selectionChanged()
{
    m_entries.selectionChanged();
    const auto &columns = m_columns.columns;
    std::size_t active = 0;
    for (std::size_t i = 0; i < columns.size(); ++i)
        if (std::ranges::any_of(m_selection.paths, [&](const QString &p) { return columns[i]->entries()->has(p); })) active = i;
    for (std::size_t i = 0; i < columns.size(); ++i) {
        auto &c = *columns[i];
        c.entries()->selectionChanged();
        c.active = i == active;
        c.open = i + 1 < columns.size() ? columns[i + 1]->path() : QString();
        emit c.changed();
    }
    emit changed();
}

// ── going places ────────────────────────────────────────────────────────────

void FilesWindow::startColumns(const QString &path)
{
    if (const auto watched = m_watcher.directories(); !watched.isEmpty()) m_watcher.removePaths(watched);
    m_columns.truncate(0);
    openColumn(path);
}

void FilesWindow::openColumn(const QString &path)
{
    auto column = std::make_unique<FilesColumn>(path, m_selection);
    QQmlEngine::setObjectOwnership(column->entries(), QQmlEngine::CppOwnership);
    sortColumn(*column);
    m_columns.append(std::move(column));
    m_watcher.addPath(path);
    load(path).detach();
}

void FilesWindow::goTo(const QString &path, bool record)
{
    if (path == m_path) return stopSearch(), update();
    if (record) {
        m_back.push(m_path);
        m_forward.clear();
    }
    m_path = path;
    m_selection.clear();
    m_renaming.clear();
    m_pending.clear();
    m_free = -1;
    stopSearch();
    m_entries.set({}); // another folder starts at the top
    startColumns(path);
    update();
    emit pathChanged();
}

void FilesWindow::goBack()
{
    if (m_back.isEmpty()) return;
    const QString from = m_path;
    m_forward.push(from);
    goTo(m_back.pop(), false);
    if (FileOps::parentOf(from) == m_path) select({from});
}

void FilesWindow::goForward()
{
    if (m_forward.isEmpty()) return;
    m_back.push(m_path);
    goTo(m_forward.pop(), false);
}

void FilesWindow::goUp()
{
    const QString from = m_path, to = FileOps::parentOf(from);
    if (to == from) return;
    go(to);
    select({from});
}

Task<> FilesWindow::load(QString path)
{
    const int ask = ++m_asked[path];
    const bool hidden = m_hidden;
    const auto [list, free] = co_await Background(this, [path, hidden] {
        return std::pair(listFolder(path, hidden), QStorageInfo(path).bytesAvailable());
    });
    if (m_asked.value(path) != ask) co_return;
    m_cache[path] = list;
    if (path == m_path) m_free = free;

    for (const auto &c : m_columns.columns)
        if (c->path() == path) sortColumn(*c);
    // What is gone is not selected, and cannot be renamed.
    QSet<QString> there;
    for (const auto &e : here()) there << e.path;
    for (const auto &c : m_columns.columns)
        for (const auto &e : c->entries()->entries()) there << e.path;
    const auto known = [&](const QString &p) { return there.contains(p); };
    m_selection.paths.removeIf([&](const QString &p) { return !known(p); });
    if (!m_renaming.isEmpty() && !known(m_renaming)) m_renaming.clear();
    applyPending();
    update();
}

void FilesWindow::reload()
{
    for (const auto &c : m_columns.columns) load(c->path()).detach();
}

// ── view ────────────────────────────────────────────────────────────────────

void FilesWindow::setView(View v)
{
    if (v == m_view) return;
    const auto before = selected();
    m_view = v;
    m_columns.truncate(1);
    // What was selected deeper in the columns is not to be seen in other views.
    m_selection.paths.removeIf([&](const QString &p) { return !m_entries.has(p); });
    if (!m_entries.has(m_selection.anchor)) m_selection.anchor.clear();
    if (v == Columns && !isSearching() && before.size() == 1 && before.first().isDir) openColumn(before.first().path);
    update();
}

void FilesWindow::sortBy(Sort s)
{
    m_ascending = s == m_sort ? !m_ascending : true;
    m_sort = s;
    for (const auto &c : m_columns.columns) sortColumn(*c);
    update();
}

void FilesWindow::toggleSidebar()
{
    m_sidebar = !m_sidebar;
    emit changed();
}

void FilesWindow::toggleHidden()
{
    m_hidden = !m_hidden;
    m_cache.removeIf([&](const auto &it) { return it.key() != m_path; });
    reload();
}

// ── search ──────────────────────────────────────────────────────────────────

void FilesWindow::stopSearch()
{
    if (m_stopSearch) m_stopSearch->store(true);
    m_stopSearch.reset();
    m_query.clear();
    m_results.clear();
    m_searching = false;
}

void FilesWindow::search(const QString &text)
{
    const QString query = text.trimmed();
    if (query == m_query) return;
    stopSearch();
    m_selection.clear();
    m_renaming.clear();
    if (query.isEmpty()) return update();
    m_query = query;
    m_searching = true;
    const auto stop = m_stopSearch = std::make_shared<std::atomic_bool>(false);
    QThreadPool::globalInstance()->start([=, hidden = m_hidden, root = m_path, self = QPointer(this)] {
        const auto tell = [&](FileList found, bool done) {
            QMetaObject::invokeMethod(qApp, [=, found = std::move(found)] {
                if (!self || *stop) return;
                self->m_results << found;
                self->m_searching = !done;
                self->update();
            }, Qt::QueuedConnection);
        };
        // The nearest first.
        static constexpr int kMostFound = 500, kMostFolders = 20000;
        std::deque<QString> folders{root};
        FileList found;
        QElapsedTimer since;
        since.start();
        for (int n = 0, visited = 0; !folders.empty() && n < kMostFound && visited < kMostFolders && !*stop; ++visited) {
            const QString folder = folders.front();
            folders.pop_front();
            for (const auto &e : listFolder(folder, hidden)) {
                if (e.isDir && !e.isLink) folders.push_back(e.path);
                if (n == kMostFound || !(e.name.contains(query, Qt::CaseInsensitive) || e.label.contains(query, Qt::CaseInsensitive))) continue;
                found << e;
                ++n;
            }
            if (found.isEmpty() || since.elapsed() < 120) continue;
            tell(std::exchange(found, {}), false);
            since.restart();
        }
        tell(found, true);
    });
    m_entries.set({});
    update();
}

// ── selection ───────────────────────────────────────────────────────────────

void FilesWindow::click(const QString &path, int column, bool toggle, bool range)
{
    if (column >= 0) {
        columnSelect(column, path);
    } else {
        m_selection.click(path, m_entries.entries(), m_many && toggle, m_many && range);
        selectionChanged();
    }
    emit clicked(path);
}

void FilesWindow::clearSelection()
{
    if (m_selection.paths.isEmpty()) return;
    m_selection.clear();
    selectionChanged();
}

void FilesWindow::selectAll()
{
    for (const auto &e : m_entries.entries()) m_selection.paths.insert(e.path);
    selectionChanged();
}

void FilesWindow::select(const QStringList &paths, bool rename)
{
    m_pending = paths;
    m_pendingRename = rename;
    applyPending();
    selectionChanged();
}

void FilesWindow::applyPending()
{
    if (m_pending.isEmpty()) return;
    const auto list = here();
    for (const auto &p : std::as_const(m_pending))
        if (!std::ranges::contains(list, p, &FileEntry::path)) return;
    const auto now = std::exchange(m_pending, {});
    m_selection.set(now);
    if (m_pendingRename && now.size() == 1) m_renaming = now.first();
    m_entries.set(sortedList(list));
    emit reveal(static_cast<int>(m_entries.indexOf(now.last())));
}

void FilesWindow::startRename(const QString &path)
{
    m_selection.only(path);
    m_renaming = path;
    selectionChanged();
}

void FilesWindow::endRename()
{
    if (m_renaming.isEmpty()) return;
    m_renaming.clear();
    emit changed();
}

void FilesWindow::columnSelect(int column, const QString &path)
{
    if (column >= m_columns.count()) return;
    m_selection.only(path);
    const auto &list = m_columns.columns[column]->entries()->entries();
    const auto e = std::ranges::find(list, path, &FileEntry::path);
    const bool opens = e != list.end() && e->isDir;
    const bool same = opens && column + 1 < m_columns.count() && m_columns.columns[column + 1]->path() == path;
    const int keep = column + (same ? 2 : 1);
    for (int i = keep; i < m_columns.count(); ++i) m_watcher.removePath(m_columns.columns[i]->path());
    m_columns.truncate(keep);
    if (opens && !same) openColumn(path);
    selectionChanged();
}

bool FilesWindow::arrow(int dx, int dy)
{
    if (m_view == Columns) return columnArrow(dx, dy), true;
    if (m_view == List && dy == 0) return false;
    const int delta = m_view == Icons ? dx + dy * perRow : dx != 0 ? dx : dy;
    if (const auto i = m_selection.step(m_entries.entries(), delta); i >= 0) emit reveal(static_cast<int>(i));
    selectionChanged();
    return true;
}

void FilesWindow::columnArrow(int dx, int dy)
{
    const auto &columns = m_columns.columns;
    const auto it = std::ranges::find(columns, true, [](const auto &c) { return c->active; });
    int at = it == columns.end() ? 0 : static_cast<int>(it - columns.begin());
    const auto &list = columns[at]->entries()->entries();
    const auto current = std::ranges::find_if(list, [&](const FileEntry &e) { return m_selection.contains(e.path); });
    const auto to = [&](int column, qsizetype index) {
        auto *c = columns[column].get();
        columnSelect(column, QString(c->entries()->entries()[index].path));
        emit c->reveal(static_cast<int>(index));
    };
    if (dy != 0) {
        if (list.isEmpty()) return;
        to(at, current == list.end() ? 0 : std::clamp<qsizetype>(current - list.begin() + dy, 0, list.size() - 1));
    } else if (dx > 0) {
        if (at + 1 < m_columns.count() && columns[at + 1]->entries()->count()) to(at + 1, 0);
    } else if (at > 0) {
        if (const auto i = columns[at - 1]->entries()->indexOf(columns[at]->path()); i >= 0) to(at - 1, i);
    }
}

} // namespace nexit
