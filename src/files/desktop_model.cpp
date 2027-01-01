#include "desktop_model.h"

#include "file_ops.h"

#include <algorithm>
#include <cmath>

namespace nexit {

using namespace std::chrono_literals;

int DesktopGrid::rows() const { return std::max(1, static_cast<int>(area.height() / kCell.height())); }
int DesktopGrid::columns() const { return std::max(1, static_cast<int>(area.width() / kCell.width())); }

QPointF DesktopGrid::cell(int column, int row) const
{
    return {area.right() - (column + 1) * kCell.width(), area.top() + row * kCell.height()};
}

QPointF DesktopGrid::snap(QPointF p) const
{
    const auto column = std::lround((area.right() - p.x() - kCell.width()) / kCell.width());
    const auto row = std::lround((p.y() - area.top()) / kCell.height());
    return cell(static_cast<int>(std::clamp(column, 0L, columns() - 1L)), static_cast<int>(std::clamp(row, 0L, rows() - 1L)));
}

QList<QPointF> DesktopGrid::layOut(const FileList &entries, const QHash<QString, QPointF> &positions) const
{
    QList<QPointF> taken, out;
    for (const auto &e : entries)
        if (const auto at = positions.constFind(e.path); at != positions.cend()) taken << *at;
    int next = 0;
    for (const auto &e : entries) {
        if (const auto at = positions.constFind(e.path); at != positions.cend()) {
            out << *at;
            continue;
        }
        QPointF p = slot(next++);
        while (taken.contains(p)) p = slot(next++);
        out << p;
    }
    return out;
}

DesktopModel::DesktopModel(QString path, QObject *parent) : EntryList(m_own, parent), m_path(std::move(path))
{
    m_settle.setSingleShot(true);
    connect(&m_settle, &QTimer::timeout, this, &DesktopModel::reload);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] {
        if (!m_settle.isActive()) m_settle.start(150ms);
    });
    m_watcher.addPath(m_path);
    reload();
}

QVariant DesktopModel::data(const QModelIndex &index, int role) const
{
    if (role == SpotRole) return QVariant::fromValue(m_spots.value(index.row()));
    return EntryList::data(index, role);
}

QHash<int, QByteArray> DesktopModel::roleNames() const
{
    auto names = EntryList::roleNames();
    names.insert(SpotRole, "spot");
    return names;
}

Task<> DesktopModel::load()
{
    const int ask = ++m_asked;
    const auto list = co_await Background(this, [path = m_path] { return sorted(listFolder(path), FileSort::Name); });
    if (ask != m_asked) co_return;
    // Places first: new icons ask for theirs at once.
    m_spots = DesktopGrid{m_area}.layOut(list, m_positions);
    set(list);
    m_own.paths.removeIf([&](const QString &p) { return !has(p); });
    if (!m_renaming.isEmpty() && !has(m_renaming)) m_renaming.clear();
    applyPending();
    // Those expected may still be on their way.
    layOut();
    selectionMoved();
}

void DesktopModel::layOut()
{
    m_spots = DesktopGrid{m_area}.layOut(entries(), m_positions);
    if (count()) emit dataChanged(index(0), index(count() - 1), {SpotRole});
}

void DesktopModel::setArea(const QRectF &area)
{
    if (area == m_area || area.width() < 1 || area.height() < 1) return;
    // Icons keep their distance to the top right corner, and stay on the screen.
    const QPointF by = area.topRight() - m_area.topRight();
    m_area = area;
    for (auto &p : m_positions) p = DesktopGrid{area}.snap(p + by);
    layOut();
    emit changed();
}

void DesktopModel::selectionMoved()
{
    selectionChanged();
    emit changed();
}

void DesktopModel::click(const QString &path, bool toggle, bool range)
{
    m_own.click(path, entries(), toggle, range);
    selectionMoved();
}

void DesktopModel::clearSelection()
{
    if (m_own.paths.isEmpty()) return;
    m_own.clear();
    selectionMoved();
}

void DesktopModel::selectIn(const QRectF &rect, const QStringList &more)
{
    QSet<QString> hit(more.begin(), more.end());
    for (int i = 0; i < count(); ++i)
        if (QRectF(m_spots[i], DesktopGrid::kCell).adjusted(10, 10, -10, -10).intersects(rect)) hit << entries()[i].path;
    if (hit == m_own.paths) return;
    m_own.paths = hit;
    selectionMoved();
}

void DesktopModel::selectAll() { selectIn(QRectF(-1e6, -1e6, 2e6, 2e6), {}); }

void DesktopModel::select(const QStringList &paths, bool rename)
{
    m_pending = paths;
    m_pendingRename = rename;
    applyPending();
    selectionMoved();
}

void DesktopModel::applyPending()
{
    if (m_pending.isEmpty() || !std::ranges::all_of(m_pending, [this](const QString &p) { return has(p); })) return;
    const auto now = std::exchange(m_pending, {});
    m_own.set(now);
    if (m_pendingRename && now.size() == 1) m_renaming = now.first();
}

void DesktopModel::step(int delta)
{
    m_own.step(entries(), delta);
    selectionMoved();
}

void DesktopModel::startRename(const QString &path)
{
    m_own.only(path);
    m_renaming = path;
    selectionMoved();
}

void DesktopModel::endRename()
{
    if (m_renaming.isEmpty()) return;
    m_renaming.clear();
    emit changed();
}

void DesktopModel::moveIcons(const QStringList &paths, const QString &dragged, QPointF to)
{
    const auto i = indexOf(dragged);
    if (i < 0) return;
    const DesktopGrid grid{m_area};
    const QPointF by = to - m_spots[i];
    QHash<QString, QPointF> moved;
    for (const auto &p : paths)
        if (const auto k = indexOf(p); k >= 0) moved[p] = grid.snap(m_spots[k] + by);
    m_positions.insert(moved);
    layOut();
}

void DesktopModel::expect(const QStringList &names, QPointF at)
{
    for (const auto &name : names) {
        m_positions[FileOps::join(m_path, name)] = DesktopGrid{m_area}.snap(at);
        at.ry() += DesktopGrid::kCell.height();
    }
}

void DesktopModel::arrange()
{
    m_positions.clear();
    layOut();
}

} // namespace nexit
