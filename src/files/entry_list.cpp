#include "entry_list.h"

#include <algorithm>

namespace nexit {

namespace {
qsizetype indexIn(const FileList &list, const QString &path)
{
    const auto it = std::ranges::find(list, path, &FileEntry::path);
    return it == list.end() ? -1 : it - list.begin();
}
} // namespace

void Selection::click(const QString &path, const FileList &order, bool toggle, bool range)
{
    if (range && !anchor.isEmpty()) {
        const auto a = indexIn(order, anchor), b = indexIn(order, path);
        if (a >= 0 && b >= 0) {
            if (!toggle) paths.clear();
            for (auto i = std::min(a, b); i <= std::max(a, b); ++i) paths.insert(order[i].path);
            return;
        }
    }
    if (!toggle) paths = {path};
    else if (!paths.remove(path)) paths.insert(path);
    anchor = path;
}

void Selection::only(const QString &path)
{
    paths = {path};
    anchor = path;
}

void Selection::set(const QStringList &these)
{
    paths = QSet<QString>(these.begin(), these.end());
    anchor = these.isEmpty() ? QString() : these.last();
}

void Selection::clear()
{
    paths.clear();
    anchor.clear();
}

qsizetype Selection::step(const FileList &order, qsizetype delta)
{
    if (order.isEmpty()) return -1;
    const auto i = anchor.isEmpty() ? -1 : indexIn(order, anchor);
    const auto next = i < 0 ? (delta > 0 ? 0 : order.size() - 1) : std::clamp<qsizetype>(i + delta, 0, order.size() - 1);
    only(order[next].path);
    return next;
}

FileList Selection::of(const FileList &order) const
{
    FileList out;
    for (const auto &e : order)
        if (paths.contains(e.path)) out << e;
    return out;
}

int EntryList::indexOf(const QString &path) const { return static_cast<int>(indexIn(m_entries, path)); }

QVariant EntryList::data(const QModelIndex &index, int role) const
{
    if (!checkIndex(index, CheckIndexOption::IndexIsValid)) return {};
    const auto &e = m_entries[index.row()];
    if (role == Entry) return QVariant::fromValue(e);
    if (role == Selected) return m_selection.contains(e.path);
    return {};
}

QHash<int, QByteArray> EntryList::roleNames() const { return {{Entry, "entry"}, {Selected, "selected"}}; }

void EntryList::set(const FileList &list)
{
    const auto before = m_entries.size();
    QSet<QString> paths;
    paths.reserve(list.size());
    for (const auto &e : list) paths.insert(e.path);

    // Those that stay, in the order they will have; have they the same now?
    QStringList stay;
    for (const auto &e : list)
        if (m_paths.contains(e.path)) stay << e.path;
    qsizetype k = 0;
    for (const auto &e : std::as_const(m_entries))
        if (paths.contains(e.path) && e.path == stay.value(k)) ++k;
    if (k != stay.size() || stay.isEmpty()) {
        if (before == 0 && list.isEmpty()) return;
        beginResetModel();
        m_entries = list;
        m_paths = paths;
        endResetModel();
        if (before != list.size()) emit countChanged();
        return;
    }
    for (auto last = m_entries.size() - 1; last >= 0; --last) {
        if (paths.contains(m_entries[last].path)) continue;
        auto first = last;
        while (first > 0 && !paths.contains(m_entries[first - 1].path)) --first;
        beginRemoveRows({}, static_cast<int>(first), static_cast<int>(last));
        m_entries.remove(first, last - first + 1);
        endRemoveRows();
        last = first;
    }
    for (qsizetype i = 0; i < list.size(); ++i) {
        if (m_paths.contains(list[i].path)) {
            if (m_entries[i] == list[i]) continue;
            m_entries[i] = list[i];
            emit dataChanged(index(static_cast<int>(i)), index(static_cast<int>(i)), {Entry});
            continue;
        }
        auto end = i + 1;
        while (end < list.size() && !m_paths.contains(list[end].path)) ++end;
        beginInsertRows({}, static_cast<int>(i), static_cast<int>(end - 1));
        m_entries.insert(i, end - i, FileEntry());
        std::copy(list.begin() + i, list.begin() + end, m_entries.begin() + i);
        endInsertRows();
        i = end - 1;
    }
    m_paths = paths;
    if (before != m_entries.size()) emit countChanged();
}

void EntryList::selectionChanged()
{
    if (!m_entries.isEmpty()) emit dataChanged(index(0), index(count() - 1), {Selected});
}

} // namespace nexit
