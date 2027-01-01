#include "window_switcher.h"

#include <algorithm>
#include <ranges>

namespace nexit {

using namespace Qt::StringLiterals;

WindowSwitcher::WindowSwitcher(ShellController *shell, QObject *parent) : QObject(parent), m_shell(shell)
{
    m_show.setSingleShot(true);
    m_show.setInterval(120);
    connect(&m_show, &QTimer::timeout, this, [this] {
        m_shown = true;
        emit changed();
    });
    connect(shell, &ShellController::changed, this, &WindowSwitcher::follow);
    follow();
}

QVariantList WindowSwitcher::windows() const
{
    QVariantList out;
    for (const int id : m_ids) {
        const auto *w = m_shell->windowById(id);
        if (!w) continue;
        const auto *app = m_shell->appById(w->appId);
        out << QVariantMap{{u"id"_s, id}, {u"title"_s, w->title}, {u"minimized"_s, w->minimized},
                           {u"iconName"_s, app ? app->iconName : u"application-x-executable"_s}};
    }
    return out;
}

void WindowSwitcher::follow()
{
    const auto there = [this](int id) { return m_shell->windowById(id) != nullptr; };
    m_recent.removeIf([&](int id) { return !there(id); });
    if (const auto *now = m_shell->focusedWindow(); !isOpen() && now && (m_recent.isEmpty() || m_recent.first() != now->id)) {
        m_recent.removeAll(now->id);
        m_recent.prepend(now->id);
    }
    if (!isOpen() || std::ranges::all_of(m_ids, there)) return;
    // A window closed meanwhile.
    const int chosen = selected();
    QList<int> left = m_ids;
    left.removeIf([&](int id) { return !there(id); });
    if (left.isEmpty()) return cancel();
    const auto at = left.indexOf(chosen);
    m_index = static_cast<int>(at >= 0 ? at : std::min<qsizetype>(m_index, left.size() - 1));
    m_ids = left;
    emit changed();
}

int WindowSwitcher::root(int id) const
{
    QList<int> seen{id};
    for (;;) {
        const auto p = m_shell->parentOf(id);
        if (!p || seen.contains(*p)) return id;
        seen << (id = *p);
    }
}

QList<int> WindowSwitcher::candidates() const
{
    QList<int> roots;
    const auto add = [&](int id) {
        if (const int r = root(id); !roots.contains(r)) roots << r;
    };
    for (const int id : m_recent) add(id);
    for (const auto &w : m_shell->windows() | std::views::reverse) add(w.id);
    std::ranges::stable_partition(roots, [this](int id) {
        const auto *w = m_shell->windowById(id);
        return w && !w->minimized;
    });
    return roots;
}

bool WindowSwitcher::opens(int key, bool alt, bool super, bool ctrl, bool shift, bool repeat)
{
    if (isOpen() || (key != Qt::Key_Tab && key != Qt::Key_Backtab) || ctrl || (!alt && !super)) return false;
    m_bySuper = !alt;
    if (!repeat) open(shift);
    return true;
}

void WindowSwitcher::open(bool back)
{
    const auto ids = candidates();
    if (ids.isEmpty()) return;
    const auto *focused = m_shell->focusedWindow();
    // On an empty desktop the first one is already another window.
    const bool onFirst = focused && root(focused->id) == ids.first();
    m_ids = ids;
    m_index = back ? static_cast<int>(ids.size()) - 1 : onFirst && ids.size() > 1 ? 1 : 0;
    m_shown = false;
    m_show.start();
    m_shell->setAppGrid(false);
    m_shell->setModal(this, true);
    emit changed();
}

bool WindowSwitcher::handleKey(int key, bool press, bool alt, bool super, bool shift)
{
    if (!isOpen()) return false;
    if (!(m_bySuper ? super : alt)) {
        commit();
        return press;
    }
    if (!press) return false;
    switch (key) {
    case Qt::Key_Tab:
    case Qt::Key_Backtab: step(shift ? -1 : 1); break;
    case Qt::Key_Right: step(1); break;
    case Qt::Key_Left: step(-1); break;
    case Qt::Key_Escape: cancel(); break;
    case Qt::Key_Return: commit(); break;
    default: break;
    }
    return true;
}

void WindowSwitcher::step(int by)
{
    const int n = static_cast<int>(m_ids.size());
    m_index = (m_index + by + n) % n;
    emit changed();
}

void WindowSwitcher::select(int windowId)
{
    const auto i = m_ids.indexOf(windowId);
    if (i < 0 || i == m_index) return;
    m_index = static_cast<int>(i);
    emit changed();
}

void WindowSwitcher::commit()
{
    const int id = selected();
    cancel();
    const auto *w = m_shell->windowById(id);
    if (!w) return;
    // The dialog used last has the keyboard again, above its window.
    const auto it = std::ranges::find_if(m_recent, [&](int r) { return root(r) == id; });
    const int last = it == m_recent.end() ? id : *it;
    if (w->minimized) m_shell->restoreWindow(id);
    else m_shell->focusWindow(id);
    if (last != id) m_shell->focusWindow(last);
}

void WindowSwitcher::cancel()
{
    if (!isOpen()) return;
    m_show.stop();
    m_ids.clear();
    m_index = 0;
    m_shown = false;
    m_shell->setModal(this, false);
    emit changed();
}

} // namespace nexit
