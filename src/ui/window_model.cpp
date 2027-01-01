#include "window_model.h"

#include "core/layout.h"

#include <QQmlEngine>

#include <algorithm>

namespace nexit {

TrackedWindow::TrackedWindow(ShellWindow w, const ShellController &shell, bool initial, QObject *parent)
    : QObject(parent), m_w(std::move(w)), m_initial(initial)
{
    if (const auto *app = shell.appById(m_w.appId)) {
        m_appName = app->name;
        m_iconName = app->iconName;
    }
    m_fixed = shell.sizeLimits(m_w.id).fixed();
    m_dialog = shell.parentOf(m_w.id).has_value();
}

void TrackedWindow::update(const ShellWindow &w, const ShellController &shell)
{
    const bool fixed = shell.sizeLimits(w.id).fixed(), dialog = shell.parentOf(w.id).has_value();
    if (w == m_w && fixed == m_fixed && dialog == m_dialog) return;
    const bool moved = m_w.rect != w.rect;
    const bool mode = moved && m_w.modeDiffers(w);
    const bool minimize = !m_w.minimized && w.minimized, restore = m_w.minimized && !w.minimized;
    if (mode) emit modeAboutToChange();
    m_w = w;
    m_fixed = fixed;
    m_dialog = dialog;
    emit updated();
    if (minimize) emit minimizing();
    if (restore) emit restoring();
    if (mode) emit modeChanged();
    else if (moved) emit dragged();
}

void TrackedWindow::setZ(int z)
{
    if (z == m_z) return;
    m_z = z;
    emit zChanged();
}

void TrackedWindow::close()
{
    if (m_closing) return;
    m_closing = true;
    emit closed();
}

void WindowModel::setShell(ShellController *shell)
{
    if (shell == m_shell) return;
    if (m_shell) disconnect(m_shell, nullptr, this, nullptr);
    m_shell = shell;
    if (shell) connect(shell, &ShellController::changed, this, &WindowModel::sync);
    sync();
    m_initial = false;
    emit shellChanged();
}

int WindowModel::rowCount(const QModelIndex &parent) const { return parent.isValid() ? 0 : static_cast<int>(m_rows.size()); }

QVariant WindowModel::data(const QModelIndex &index, int role) const
{
    if (role != WindowRole || !checkIndex(index, CheckIndexOption::IndexIsValid)) return {};
    return QVariant::fromValue(m_rows[index.row()].get());
}

QHash<int, QByteArray> WindowModel::roleNames() const { return {{WindowRole, "win"}}; }

TrackedWindow *WindowModel::find(int id) const
{
    const auto it = std::ranges::find(m_rows, id, [](const auto &r) { return r->windowId(); });
    return it == m_rows.end() ? nullptr : it->get();
}

void WindowModel::sync()
{
    if (!m_shell) return;
    const auto current = m_shell->windows(); // a copy: listeners may change the shell
    std::vector<int> next;
    for (const auto &w : current) {
        next.push_back(w.id);
        if (auto *t = find(w.id)) {
            t->update(w, *m_shell);
            continue;
        }
        const int row = rowCount();
        beginInsertRows({}, row, row);
        m_rows.push_back(std::make_unique<TrackedWindow>(w, *m_shell, m_initial, nullptr));
        QQmlEngine::setObjectOwnership(m_rows.back().get(), QQmlEngine::CppOwnership);
        endInsertRows();
    }
    // Ghosts stay where they were.
    for (std::size_t i = 0; i < m_order.size(); ++i) {
        const int id = m_order[i];
        if (std::ranges::contains(next, id) || !find(id)) continue;
        next.insert(next.begin() + static_cast<std::ptrdiff_t>(std::min(i, next.size())), id);
    }
    m_order = std::move(next);
    for (std::size_t i = 0; i < m_order.size(); ++i) find(m_order[i])->setZ(static_cast<int>(i));

    std::vector<TrackedWindow *> gone;
    for (const auto &r : m_rows)
        if (std::ranges::find(current, r->windowId(), &ShellWindow::id) == current.end()) gone.push_back(r.get());
    for (auto *t : gone) t->close();
}

void WindowModel::release(int windowId)
{
    const auto it = std::ranges::find(m_rows, windowId, [](const auto &r) { return r->windowId(); });
    if (it == m_rows.end() || !(*it)->closing()) return;
    const int row = static_cast<int>(it - m_rows.begin());
    beginRemoveRows({}, row, row);
    auto *old = it->release();
    m_rows.erase(it);
    endRemoveRows();
    std::erase(m_order, windowId);
    old->deleteLater(); // its item may still be handling the end of the animation
}

QVariantList WindowModel::spreadIds(const QString &appId) const
{
    QVariantList out;
    for (const auto &w : m_shell->windows())
        if (w.workspace == m_shell->currentWorkspace() && !w.minimized && (appId.isEmpty() || w.appId == appId)) out << w.id;
    return out;
}

QVariantMap WindowModel::spreadTargets(const QVariantList &ids, const QRectF &primaryArea) const
{
    const QRectF primary = m_shell->primaryScreen();
    const bool many = m_shell->screens().size() > 1;
    struct Group {
        QRectF screen;
        std::vector<int> ids;
        std::vector<QRectF> rects;
    };
    std::vector<Group> groups;
    for (const auto &w : m_shell->windows()) {
        if (w.minimized || !ids.contains(w.id)) continue;
        const QRectF on = many ? m_shell->screenOf(w.rect).rect : primary;
        auto it = std::ranges::find(groups, on, &Group::screen);
        if (it == groups.end()) it = groups.insert(groups.end(), Group{on, {}, {}});
        it->ids.push_back(w.id);
        it->rects.push_back(w.rect);
    }
    QVariantMap out;
    for (const auto &g : groups) {
        const auto slots_ = spreadLayout(g.rects, g.screen == primary ? primaryArea : g.screen.adjusted(48, 48, -48, -48));
        for (std::size_t i = 0; i < slots_.size(); ++i) out[QString::number(g.ids[i])] = slots_[i];
    }
    return out;
}

} // namespace nexit
