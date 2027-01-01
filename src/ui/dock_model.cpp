#include "dock_model.h"

#include <QQmlEngine>

#include <algorithm>
#include <cmath>
#include <limits>
#include <map>

namespace nexit {

using namespace Qt::StringLiterals;

DockModel::DockModel(QObject *parent) : QAbstractListModel(parent), m_pointerX(std::numeric_limits<double>::quiet_NaN())
{
    m_slide.setStartValue(0.0);
    m_slide.setEndValue(1.0);
    m_slide.setDuration(240);
    connect(&m_slide, &QVariantAnimation::valueChanged, this, [this](const QVariant &v) {
        m_glide = kEaseOutCubic.at(v.toDouble());
        emit layoutChanged_();
    });
}

void DockModel::setShell(ShellController *shell)
{
    if (shell == m_shell) return;
    if (m_shell) disconnect(m_shell, nullptr, this, nullptr);
    m_shell = shell;
    if (shell) connect(shell, &ShellController::changed, this, &DockModel::sync);
    sync();
    emit shellChanged();
}

int DockModel::rowCount(const QModelIndex &parent) const { return parent.isValid() ? 0 : static_cast<int>(m_rows.size()); }

QVariant DockModel::data(const QModelIndex &index, int role) const
{
    if (role != Qt::UserRole + 1 || !checkIndex(index, CheckIndexOption::IndexIsValid)) return {};
    return QVariant::fromValue(m_rows[index.row()].get());
}

QHash<int, QByteArray> DockModel::roleNames() const { return {{Qt::UserRole + 1, "entry"}}; }

DockEntry *DockModel::find(const QString &key) const
{
    const auto it = std::ranges::find(m_rows, key, [](const auto &e) { return e->key; });
    return it == m_rows.end() ? nullptr : it->get();
}

void DockModel::sync()
{
    if (!m_shell) return;
    if (m_rows.empty()) replaceRows(); // the first time everything is there at once
    else glideAfter([this] { replaceRows(); });
}

void DockModel::glideAfter(const std::function<void()> &change)
{
    const double rest = 1 - m_glide;
    std::map<QString, double> places;
    for (const auto &e : m_rows) places[e->key] = m_baseLeft + e->left + e->shift * rest;
    const double left = barLeft(), width = barWidth();
    change();
    // Where things are now if nothing slides.
    const double newLeft = m_baseLeft + m_left - inset(), newWidth = m_width + inset() * 2;
    bool same = places.size() == m_rows.size();
    for (const auto &e : m_rows) {
        const auto was = places.find(e->key);
        same = same && was != places.end() && std::abs(was->second - m_baseLeft - e->left) < 0.01;
    }
    if (same) return;
    for (const auto &e : m_rows) {
        const auto was = places.find(e->key);
        e->fresh = was == places.end();
        e->shift = e->fresh ? 0 : was->second - m_baseLeft - e->left;
        emit e->shiftChanged();
    }
    m_barShift = left - newLeft;
    m_barGrowth = width - newWidth;
    m_glide = 0;
    m_slide.stop();
    m_slide.start();
    emit layoutChanged_();
}

void DockModel::replaceRows()
{
    const auto running = m_shell->runningApps();
    const auto attention = m_shell->attentionApps();
    std::vector<std::unique_ptr<DockEntry>> want;
    const auto add = [&](const QString &key, const QString &kind) -> DockEntry & {
        auto &e = want.emplace_back(std::make_unique<DockEntry>());
        e->key = key;
        e->kind = kind;
        return *e;
    };
    const auto addApp = [&](const AppEntry &app, bool pinned) {
        auto &e = add(u"app:"_s + app.id, u"app"_s);
        e.appId = app.id;
        e.label = app.name;
        e.iconName = app.iconName;
        e.pinned = pinned;
        if (const auto it = std::ranges::find(running, app.id, &std::pair<QString, AppRunState>::first); it != running.end()) {
            e.running = it->second == AppRunState::Running;
            e.launching = !e.running;
        }
        e.bouncing = e.launching || attention.contains(app.id);
    };
    const auto pins = m_shell->pinnedAppIds();
    for (const auto &id : pins)
        if (const auto *app = m_shell->appById(id)) addApp(*app, true);
    bool first = true;
    for (const auto &[id, state] : running) {
        const auto *app = m_shell->appById(id);
        if (!app || pins.contains(id)) continue;
        if (std::exchange(first, false)) add(u"sep:running"_s, u"separator"_s);
        addApp(*app, false);
    }
    add(u"sep:trash"_s, u"separator"_s);
    auto &downloads = add(u"folder:downloads"_s, u"folder"_s);
    downloads.label = u"Downloads"_s;
    downloads.iconName = u"folder-download"_s;
    for (const auto &w : m_shell->windows()) {
        if (!w.minimized) continue;
        auto &e = add(u"win:"_s + QString::number(w.id), u"minimized"_s);
        e.windowId = w.id;
        e.appId = w.appId;
        e.label = w.title;
        if (const auto *app = m_shell->appById(w.appId)) e.iconName = app->iconName;
    }
    auto &trash = add(u"trash"_s, u"trash"_s);
    trash.label = u"Trash"_s;
    trash.iconName = m_trashFull ? u"user-trash-full"_s : u"user-trash"_s;

    // Turn what there is into what should be; entries that stay keep their
    // items, so a drag or a bounce goes on.
    for (int i = rowCount() - 1; i >= 0; --i) {
        if (std::ranges::contains(want, m_rows[i]->key, [](const auto &e) { return e->key; })) continue;
        beginRemoveRows({}, i, i);
        m_rows[i].release()->deleteLater();
        m_rows.erase(m_rows.begin() + i);
        endRemoveRows();
    }
    for (int i = 0; i < static_cast<int>(want.size()); ++i) {
        auto &w = want[i];
        const auto it = std::ranges::find(m_rows, w->key, [](const auto &e) { return e->key; });
        if (it == m_rows.end()) {
            beginInsertRows({}, i, i);
            QQmlEngine::setObjectOwnership(w.get(), QQmlEngine::CppOwnership);
            m_rows.insert(m_rows.begin() + i, std::move(w));
            endInsertRows();
            continue;
        }
        if (const int from = static_cast<int>(it - m_rows.begin()); from != i) {
            beginMoveRows({}, from, from, {}, i); // always towards the front
            std::rotate(m_rows.begin() + i, m_rows.begin() + from, m_rows.begin() + from + 1);
            endMoveRows();
        }
        auto &e = *m_rows[i];
        if (e.label != w->label || e.iconName != w->iconName || e.running != w->running || e.bouncing != w->bouncing || e.pinned != w->pinned
            || e.launching != w->launching) {
            e.label = w->label;
            e.iconName = w->iconName;
            e.running = w->running;
            e.launching = w->launching;
            e.bouncing = w->bouncing;
            e.pinned = w->pinned;
            emit e.stateChanged();
        }
    }
    layOut();
}

void DockModel::layOut()
{
    std::vector<bool> kinds;
    std::vector<DockEntry *> shown;
    for (const auto &e : m_rows) {
        const bool removing = !m_removing.isEmpty() && e->kind == "app"_L1 && e->appId == m_removing;
        if (removing != e->removing) {
            e->removing = removing;
            emit e->placeChanged();
        }
        if (removing) continue;
        kinds.push_back(!e->separator());
        shown.push_back(e.get());
    }
    m_metrics = dockFitted(kinds, {}, m_available);
    m_baseLeft = (m_available - dockBaseWidth(kinds, m_metrics)) / 2;
    const auto pointer = std::isnan(m_pointerX) ? std::nullopt : std::optional(m_pointerX);
    const auto r = dockLayout(kinds, m_metrics, pointer, m_hover);
    m_left = r.left;
    m_width = r.width;
    m_tallest = m_metrics.iconSize;
    for (std::size_t i = 0; i < shown.size(); ++i) {
        auto &e = *shown[i];
        const auto &s = r.slots_[i];
        m_tallest = std::max(m_tallest, m_metrics.iconSize * s.scale);
        if (e.left == s.left && e.width == s.width && e.scale == s.scale) continue;
        e.left = s.left;
        e.width = s.width;
        e.scale = s.scale;
        emit e.placeChanged();
    }
    emit layoutChanged_();
}

DockEntry *DockModel::entryAt(double x) const
{
    for (const auto &e : m_rows)
        if (!e->separator() && !e->removing && x >= e->left && x < e->left + e->width) return e.get();
    return nullptr;
}

void DockModel::dragTo(const QString &appId, double x)
{
    int target = 0;
    for (const auto &e : m_rows)
        if (e->kind == "app"_L1 && e->pinned && e->appId != appId && e->left + e->width / 2 < x) ++target;
    m_shell->movePinned(appId, target);
}

void DockModel::tap(const QString &key)
{
    const auto *e = find(key);
    if (!e) return;
    if (e->kind == "app"_L1) m_shell->dockActivate(QString(e->appId));
    else if (e->kind == "minimized"_L1) m_shell->restoreWindow(e->windowId);
    else if (!e->separator()) emit filesWanted(u"open_"_s + (e->kind == "trash"_L1 ? u"trash"_s : u"downloads"_s));
}

QVariantList DockModel::menuFor(const QString &key) const
{
    const auto *e = find(key);
    if (!e || e->separator()) return {};
    std::vector<MenuEntry> out;
    const auto action = [&](const QString &id, const QString &label, bool enabled = true, bool checked = false) {
        out.emplace_back(MenuAction{id, label, {}, enabled, checked});
    };
    if (e->kind == "minimized"_L1) {
        action(u"restore"_s, u"Restore"_s);
        action(u"close"_s, u"Close"_s);
    } else if (e->kind == "folder"_L1) {
        action(u"open"_s, u"Open"_s);
        action(u"show_in_files"_s, u"Show in Klara Files"_s);
    } else if (e->kind == "trash"_L1) {
        action(u"open"_s, u"Open"_s);
        out.emplace_back(MenuDivider{});
        action(u"empty_trash"_s, u"Empty Trash"_s, m_trashFull);
    } else {
        const auto *app = m_shell->appById(e->appId);
        const bool persistent = app && app->persistent;
        for (const auto &w : m_shell->windows())
            if (w.appId == e->appId) action(u"win:"_s + QString::number(w.id), w.title + (w.minimized ? u"  (minimized)"_s : QString()));
        if (!out.empty()) out.emplace_back(MenuDivider{});
        action(u"keep"_s, u"Keep in Dock"_s, !persistent, e->pinned);
        action(u"show_in_files"_s, u"Show in Klara Files"_s);
        out.emplace_back(MenuDivider{});
        if (e->running || e->launching) action(u"quit"_s, u"Quit"_s, !persistent);
        else action(u"open"_s, u"Open"_s);
    }
    return toVariant(out);
}

void DockModel::menuAction(const QString &key, const QString &action)
{
    if (action.startsWith("win:"_L1)) return m_shell->restoreWindow(action.sliced(4).toInt());
    const auto *e = find(key);
    if (!e) return;
    const QString appId = e->appId; // `e` may go with the change
    if (action == "restore"_L1) m_shell->restoreWindow(e->windowId);
    else if (action == "close"_L1) m_shell->closeWindow(e->windowId);
    else if (action == "keep"_L1) m_shell->togglePinned(appId);
    else if (action == "quit"_L1) m_shell->quit(appId);
    else if (action == "open"_L1 && e->kind == "app"_L1) m_shell->launch(appId);
    else if (action == "empty_trash"_L1) emit filesWanted(action);
    else if (action == "open"_L1 || action == "show_in_files"_L1) emit filesWanted(u"open_"_s + (e->kind == "app"_L1 ? u"applications"_s : e->kind == "trash"_L1 ? u"trash"_s : u"downloads"_s));
}

} // namespace nexit
