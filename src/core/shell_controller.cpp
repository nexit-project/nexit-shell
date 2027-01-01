#include "shell_controller.h"

#include <QLineF>
#include <QProcess>

#include <algorithm>
#include <ranges>

namespace nexit {

using namespace Qt::StringLiterals;

void ShellController::toggleSpread(const QString &appId)
{
    if (spreadActive() && spreadAppId() == appId) dismissSpread();
    else requestSpread(appId);
}

void ShellController::setAppGrid(bool open)
{
    if (open == m_appGrid) return;
    m_appGrid = open;
    if (open && spreadActive()) dismissSpread();
    emit changed();
}

void ShellController::setModal(const QObject *owner, bool modal)
{
    if (modal ? m_modal.insert(owner).second : m_modal.erase(owner) > 0) emit changed();
}

void ShellController::setMenuOpen(bool open)
{
    if (open == m_menuOpen) return;
    m_menuOpen = open;
    emit changed();
}

const AppEntry *ShellController::appById(const QString &id) const
{
    const auto it = std::ranges::find(catalog(), id, &AppEntry::id);
    return it == catalog().end() ? nullptr : &*it;
}

const AppEntry &ShellController::focusedApp() const
{
    static const AppEntry none;
    const auto *a = appById(focusedAppId());
    return a ? *a : none;
}

const ShellWindow *ShellController::windowById(int id) const
{
    const auto it = std::ranges::find(windows(), id, &ShellWindow::id);
    return it == windows().end() ? nullptr : &*it;
}

const ShellWindow *ShellController::topWindowOf(const QString &appId) const
{
    for (const auto &w : windows() | std::views::reverse)
        if (w.appId == appId && !w.minimized && w.workspace == currentWorkspace()) return &w;
    return nullptr;
}

void ShellController::resizeFrom(int windowId, const QRectF &start, int sx, int sy, QPointF by)
{
    resizeWindow(windowId, sizeLimits(windowId).resize(start, sx, sy, by, topLimit(start)));
}

std::optional<SnapPreview> ShellController::snapPreview() const
{
    return m_snapPreview && windowById(m_snapPreview->windowId) ? m_snapPreview : std::nullopt;
}

void ShellController::dragWindow(int windowId, QPointF delta, QPointF pointer)
{
    m_snapPreview = snapAt(windowId, pointer);
    moveWindow(windowId, delta, pointer);
}

void ShellController::endDrag(int windowId, bool cancelled)
{
    const auto p = snapPreview();
    if (!m_snapPreview) return;
    m_snapPreview.reset();
    if (cancelled || !p || p->windowId != windowId) {
        emit changed();
        return;
    }
    if (p->zone) return snapWindow(windowId, p->zone, p->rect);
    if (!windowById(windowId)->zoomed) toggleZoom(windowId);
    else emit changed();
}

std::optional<SnapPreview> ShellController::snapAt(int windowId, QPointF p) const
{
    const auto *w = windowById(windowId);
    const auto limits = sizeLimits(windowId);
    if (!w || w->fullscreen || limits.fixed()) return std::nullopt;
    const QRectF here(p.x() - 1, p.y() - 1, 2, 2);
    const QRectF screen = screenOf(here).rect;
    constexpr double near = 8;
    const auto all = screens();
    // Only where the desktop ends: the pointer must get to the next monitor.
    const auto ends = [&](QPointF by) {
        return std::ranges::none_of(all, [&](const ShellScreen &s) { return s.rect != screen && s.rect.contains(p + by * near * 2); });
    };
    const bool left = p.x() < screen.left() + near && ends({-1, 0});
    const bool right = p.x() >= screen.right() - near && ends({1, 0});
    const QRectF area = workAreaOf(here);
    if (left || right) {
        const double corner = screen.height() / 6;
        const SnapZone zone{left ? -1 : 1, p.y() < screen.top() + corner ? -1 : p.y() > screen.bottom() - corner ? 1 : 0};
        return SnapPreview{windowId, zone, zone.within(area, limits)};
    }
    if (p.y() < screen.top() + near && ends({0, -1})) return SnapPreview{windowId, std::nullopt, area};
    return std::nullopt;
}

void ShellController::snapTowards(int windowId, Direction to)
{
    const auto *w = windowById(windowId);
    if (!w || w->minimized || w->fullscreen || sizeLimits(windowId).fixed()) return;
    const auto now = w->snap;
    switch (to) {
    case Direction::Left:
    case Direction::Right: {
        const int x = to == Direction::Left ? -1 : 1;
        if (now && now->x == x) snapWindow(windowId, std::nullopt);
        else snapWindow(windowId, SnapZone{x, now ? now->y : 0});
        break;
    }
    case Direction::Up:
        if (!now || now->y < 0) {
            if (!w->zoomed) toggleZoom(windowId);
        } else {
            snapWindow(windowId, SnapZone{now->x, now->y - 1});
        }
        break;
    case Direction::Down:
        if (w->zoomed || (now && now->y == 1)) snapWindow(windowId, std::nullopt);
        else if (now) snapWindow(windowId, SnapZone{now->x, now->y + 1});
        break;
    }
}

std::vector<ShellScreen> ShellController::screens() const { return {{QString(), QRectF(QPointF(), screenSize()), true}}; }

QRectF ShellController::primaryScreen() const
{
    const auto all = screens();
    const auto it = std::ranges::find(all, true, &ShellScreen::primary);
    return it == all.end() ? all.front().rect : it->rect;
}

ShellScreen ShellController::screenOf(const QRectF &r) const
{
    const auto all = screens();
    ShellScreen best = all.front();
    double most = 0, least = kInfinity;
    for (const auto &s : all) {
        const QRectF x = s.rect.intersected(r);
        const double on = x.isEmpty() ? 0 : x.width() * x.height();
        const double away = QLineF(s.rect.center(), r.center()).length();
        if (on > most || (most == 0 && on == 0 && away < least)) best = s;
        most = std::max(most, on);
        least = std::min(least, away);
    }
    return best;
}

QRectF ShellController::workAreaOf(const QRectF &r) const
{
    const auto s = screenOf(r);
    return s.rect == primaryScreen() ? workArea() : s.rect;
}

double ShellController::topLimit(const QRectF &r) const
{
    const QRectF primary = primaryScreen();
    double top = kInfinity;
    for (const auto &s : screens()) {
        if (s.rect.right() <= r.left() || s.rect.left() >= r.right()) continue;
        top = std::min(top, s.rect == primary ? workArea().top() : s.rect.top());
    }
    return top == kInfinity ? -kInfinity : top;
}

const ShellWindow *ShellController::fullscreenWindow() const
{
    const bool many = screens().size() > 1;
    for (const auto &w : windows() | std::views::reverse) {
        if (w.minimized || w.workspace != currentWorkspace()) continue;
        if (many && screenOf(w.rect).rect != primaryScreen()) continue;
        return w.fullscreen ? &w : nullptr;
    }
    return nullptr;
}

void ShellController::dockActivate(const QString &appId)
{
    if (appId == kLauncherAppId) return setAppGrid(!m_appGrid);
    if (m_appGrid) {
        // Choosing an app closes the app grid and shows the app.
        setAppGrid(false);
        return activate(appId);
    }
    const auto running = runningApps();
    const auto it = std::ranges::find(running, appId, &std::pair<QString, AppRunState>::first);
    if (it == running.end()) return launch(appId);
    if (it->second == AppRunState::Launching) return;
    if (focusedAppId() != appId) return activate(appId);
    for (const auto &w : windows() | std::views::reverse)
        if (w.appId == appId && w.minimized) return restoreWindow(w.id);
    requestSpread(appId);
}

bool ShellController::closeHeldBack(const QString &appId, const QList<int> &ids) const
{
    const auto guard = m_guards.value(appId);
    return !ids.isEmpty() && guard && guard(ids);
}

bool ShellController::dispatchToInProcessApp(const QString &appId, const QString &actionId) const
{
    const auto handler = m_handlers.value(appId);
    return handler && handler(actionId);
}

// ── for QML ─────────────────────────────────────────────────────────────────

int ShellController::focusedWindowId() const
{
    const auto *w = focusedWindow();
    return w ? w->id : -1;
}

int ShellController::fullscreenWindowId() const
{
    const auto *w = fullscreenWindow();
    return w ? w->id : -1;
}

QVariant ShellController::snapPreviewVariant() const
{
    const auto p = snapPreview();
    return p ? QVariant(QVariantMap{{u"windowId"_s, p->windowId}, {u"rect"_s, p->rect}}) : QVariant();
}

MenuItemState ShellController::stateOf(const AppEntry &app, const MenuAction &item) const
{
    MenuItemState s{item.enabled, item.checked, {}};
    const QString &id = item.id;
    const auto *w = app.id == focusedAppId() ? focusedWindow() : topWindowOf(app.id);
    const auto visible = [&](bool own) {
        return std::ranges::any_of(windows(), [&](const ShellWindow &x) { return !x.minimized && (x.appId == app.id) == own; });
    };
    static const QSet<QString> needWindow{u"close_window"_s, u"undo"_s, u"redo"_s, u"cut"_s, u"copy"_s, u"paste"_s, u"select_all"_s};
    if (id == "minimize"_L1) {
        s.enabled = w && !w->fullscreen;
    } else if (id == "zoom"_L1 || id == "snap_left"_L1 || id == "snap_right"_L1) {
        s.enabled = w && !w->fullscreen && !sizeLimits(w->id).fixed();
    } else if (id == "enter_fullscreen"_L1) {
        s.enabled = w && (w->fullscreen || !sizeLimits(w->id).fixed());
        if (w && w->fullscreen) s.label = u"Exit Full Screen"_s;
    } else if (id == "hide"_L1) {
        s.enabled = visible(true);
    } else if (id == "hide_others"_L1) {
        s.enabled = visible(false);
    } else if (id == "show_all"_L1) {
        s.enabled = anyHidden();
    } else if (id == "bring_all_to_front"_L1) {
        s.enabled = visible(true);
    } else if (needWindow.contains(id) && app.id != kFilesAppId) {
        s.enabled = w != nullptr;
    } else if (id == "close_window"_L1) {
        s.enabled = w != nullptr;
    }
    if (const auto of = m_states.value(app.id))
        if (const auto own = of(id)) {
            s.enabled = s.enabled && own->enabled;
            s.checked = own->checked;
            if (!own->label.isEmpty()) s.label = own->label;
        }
    return s;
}

std::vector<MenuBarMenu> ShellController::menusOf(const AppEntry &app) const
{
    auto all = app.menus();
    std::vector<const ShellWindow *> open;
    for (const auto &w : windows())
        if (w.appId == app.id) open.push_back(&w);
    std::ranges::sort(open, {}, &ShellWindow::id); // they keep their places
    if (!open.empty() && all.size() > 1) {
        auto &items = all[all.size() - 2].items; // Window comes before Help
        items.emplace_back(MenuDivider{});
        const auto *front = app.id == focusedAppId() ? focusedWindow() : nullptr;
        for (const auto *w : open) items.emplace_back(MenuAction{u"window:%1"_s.arg(w->id), w->title.isEmpty() ? app.name : w->title, {}, true, w == front});
    }
    for (auto &m : all)
        for (auto &entry : m.items)
            if (auto *a = std::get_if<MenuAction>(&entry); a && !a->id.startsWith("window:"_L1)) {
                const auto s = stateOf(app, *a);
                a->enabled = s.enabled;
                a->checked = s.checked;
                if (!s.label.isEmpty()) a->label = s.label;
            }
    return all;
}

std::vector<MenuBarMenu> ShellController::currentMenus() const
{
    std::vector<MenuBarMenu> all{menus::system(appById(u"store"_s) != nullptr)};
    if (const auto of = m_states.value(QString()))
        for (auto &entry : all.front().items)
            if (auto *a = std::get_if<MenuAction>(&entry))
                if (const auto s = of(a->id)) a->enabled = a->enabled && s->enabled;
    for (auto &m : menusOf(focusedApp())) all.push_back(std::move(m));
    return all;
}

QVariantList ShellController::menus() const { return toVariant(currentMenus()); }

QVariantList ShellController::menuItems(int index) const
{
    const auto all = currentMenus();
    return index >= 0 && index < int(all.size()) ? toVariant(all[std::size_t(index)].items) : QVariantList();
}

QVariantMap ShellController::app(const QString &appId) const
{
    const auto *a = appById(appId);
    if (!a) return {};
    return {{u"id"_s, a->id}, {u"name"_s, a->name}, {u"iconName"_s, a->iconName}, {u"about"_s, a->about}, {u"persistent"_s, a->persistent}};
}

QVariantList ShellController::appMenus(const QString &appId) const
{
    const auto *a = appById(appId);
    return a ? toVariant(menusOf(*a)) : QVariantList();
}

QVariantList ShellController::quittableApps() const
{
    QVariantList out;
    for (const auto &[id, state] : runningApps())
        if (const auto *a = appById(id); a && !a->persistent) out << app(id);
    return out;
}

QVariantList ShellController::windowsOf(int workspace) const
{
    QVariantList out;
    for (const auto &w : windows())
        if (w.workspace == workspace && !w.minimized) out << QVariantMap{{u"id"_s, w.id}, {u"rect"_s, w.rect}};
    return out;
}

namespace {
constexpr int kNoMatch = 9;

/// 0 it starts with the query, 1 one of its words does, 2 it is somewhere
/// inside, or all its words are.
int matchRank(const QString &name, const QString &query)
{
    static const QString separators = QStringLiteral(" \t-_.");
    const auto first = name.indexOf(query);
    if (first == 0) return 0;
    for (auto i = first; i > 0; i = name.indexOf(query, i + 1))
        if (separators.contains(name[i - 1])) return 1;
    if (first > 0) return 2;
    if (!query.contains(u' ')) return kNoMatch;
    return std::ranges::all_of(query.split(u' '), [&](const QString &w) { return name.contains(w); }) ? 2 : kNoMatch;
}
} // namespace

QVariantList ShellController::searchApps(const QString &query) const
{
    std::vector<const AppEntry *> items;
    for (const auto &a : catalog())
        if (a.id != kLauncherAppId) items.push_back(&a);
    std::ranges::stable_sort(items, {}, [](const AppEntry *a) { return a->name.toLower(); });
    const QString q = query.trimmed().toLower();
    const auto rank = [&](const AppEntry *a) {
        if (q.isEmpty()) return 0;
        const int r = matchRank(a->name.toLower(), q);
        return r < kNoMatch ? r : matchRank((a->id + u' ' + a->keywords).toLower(), q) < kNoMatch ? 3 : 4;
    };
    QVariantList out;
    for (int r = 0; r < 4; ++r)
        for (const auto *a : items)
            if (rank(a) == r) out << app(a->id);
    return out;
}

bool ShellController::run(const QStringList &argv, const QString &dir)
{
    return QProcess::startDetached(argv.first(), argv.mid(1), dir);
}

} // namespace nexit
