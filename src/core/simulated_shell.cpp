#include "simulated_shell.h"

#include <QDebug>

#include <algorithm>
#include <ranges>

namespace nexit {

using namespace Qt::StringLiterals;

namespace {
double fit(double v, double lo, double hi) { return hi < lo ? lo : std::clamp(v, lo, hi); }
} // namespace

SimulatedShell::SimulatedShell(std::vector<AppEntry> catalog, QStringList pinned, std::chrono::milliseconds launchDelay, QObject *parent)
    : ShellController(parent), m_launchDelay(launchDelay), m_catalog(std::move(catalog)), m_pinned(std::move(pinned))
{
    m_running.emplace_back(kFilesAppId, AppRunState::Running);
    addWindow(kFilesAppId);
}

const ShellWindow *SimulatedShell::focusedWindow() const
{
    if (const auto *w = m_chosen ? windowById(*m_chosen) : nullptr; w && w->appId == m_focused && !w->minimized && w->workspace == m_workspace)
        return w;
    return topWindowOf(m_focused);
}

// ── Workspaces ──────────────────────────────────────────────────────────────

void SimulatedShell::switchWorkspace(int index)
{
    const int i = std::clamp(index, 0, m_workspaceCount - 1);
    const bool moved = i != m_workspace;
    m_workspace = i;
    endSpread();
    if (moved) focusTopmost();
    emit changed();
}

void SimulatedShell::addWorkspace()
{
    if (m_workspaceCount >= 16) return;
    ++m_workspaceCount;
    emit changed();
}

void SimulatedShell::removeWorkspace(int index)
{
    if (m_workspaceCount <= 1 || index < 0 || index >= m_workspaceCount) return;
    const int target = index == 0 ? 0 : index - 1;
    for (auto &w : m_windows) {
        if (w.workspace == index) w.workspace = target;
        else if (w.workspace > index) --w.workspace;
    }
    --m_workspaceCount;
    if (m_workspace > index || m_workspace >= m_workspaceCount) m_workspace = std::clamp(m_workspace - 1, 0, m_workspaceCount - 1);
    focusTopmost();
    emit changed();
}

void SimulatedShell::moveWindowToWorkspace(int windowId, int workspace)
{
    auto *w = byId(windowId);
    if (!w || workspace < 0 || workspace >= m_workspaceCount || w->workspace == workspace) return;
    w->workspace = workspace;
    if (w->appId == m_focused) focusTopmost();
    emit changed();
}

void SimulatedShell::requestSpread(const QString &appId)
{
    m_spreadApp = appId;
    m_spreadActive = true;
    emit changed();
}

void SimulatedShell::dismissSpread()
{
    if (!m_spreadActive) return;
    endSpread();
    emit changed();
}

void SimulatedShell::endSpread()
{
    m_spreadActive = false;
    m_spreadApp.clear();
}

// ── apps ────────────────────────────────────────────────────────────────────

int SimulatedShell::openWindow(const QString &appId, const QString &title, std::optional<QRectF> rect)
{
    if (!runState(appId)) m_running.emplace_back(appId, AppRunState::Running);
    const int id = addWindow(appId, title, rect);
    m_focused = appId;
    emit changed();
    return id;
}

void SimulatedShell::setWindowTitle(int windowId, const QString &title)
{
    auto *w = byId(windowId);
    if (!w || w->title == title) return;
    w->title = title;
    emit changed();
}

void SimulatedShell::focusDesktop()
{
    if (m_focused == kFilesAppId) return;
    m_focused = kFilesAppId;
    emit changed();
}

void SimulatedShell::launch(const QString &appId)
{
    if (appId == kLauncherAppId) return setAppGrid(true);
    if (runState(appId)) return activate(appId);
    if (!appById(appId)) return;
    m_running.emplace_back(appId, AppRunState::Launching);
    emit changed();
    auto *timer = new QTimer(this);
    timer->setSingleShot(true);
    m_launchTimers[appId] = timer;
    connect(timer, &QTimer::timeout, this, [this, appId, timer] {
        m_launchTimers.remove(appId);
        timer->deleteLater();
        auto *state = runState(appId);
        if (!state) return;
        *state = AppRunState::Running;
        addWindow(appId);
        m_focused = appId;
        emit changed();
    });
    timer->start(m_launchDelay);
}

void SimulatedShell::activate(const QString &appId)
{
    const auto *state = runState(appId);
    if (!state) return launch(appId);
    if (*state == AppRunState::Launching) return;
    const bool here = std::ranges::any_of(m_windows, [&](const ShellWindow &w) { return w.appId == appId && w.workspace == m_workspace && !w.minimized; });
    if (!here) {
        ShellWindow *elsewhere = nullptr, *minimized = nullptr;
        for (auto &w : m_windows)
            if (w.appId == appId) (w.minimized ? minimized : elsewhere) = &w;
        if (elsewhere) {
            // Activating an app jumps to the Workspace of its window.
            m_workspace = elsewhere->workspace;
        } else if (minimized) {
            minimized->minimized = false;
            minimized->workspace = m_workspace;
        } else {
            addWindow(appId);
        }
    }
    endSpread();
    m_chosen.reset();
    // Raise all of the app's windows, keeping their relative order.
    std::ranges::stable_partition(m_windows, [&](const ShellWindow &w) { return w.appId != appId; });
    m_focused = appId;
    emit changed();
}

void SimulatedShell::quit(const QString &appId)
{
    if (!appById(appId)) return;
    QList<int> ids;
    for (const auto &w : m_windows)
        if (w.appId == appId) ids << w.id;
    if (!closeHeldBack(appId, ids)) end(appId);
}

void SimulatedShell::forceQuit(const QString &appId)
{
    if (appById(appId)) end(appId);
}

void SimulatedShell::end(const QString &appId)
{
    const bool persistent = appById(appId)->persistent;
    std::erase_if(m_windows, [&](const ShellWindow &w) { return w.appId == appId; });
    if (!persistent) {
        delete m_launchTimers.take(appId).data();
        std::erase_if(m_running, [&](const auto &r) { return r.first == appId; });
        if (m_focused == appId) focusTopmost();
    }
    emit changed();
}

// ── windows ─────────────────────────────────────────────────────────────────

void SimulatedShell::focusWindow(int windowId)
{
    auto *w = byId(windowId);
    if (!w) return;
    m_focused = w->appId;
    m_workspace = w->workspace;
    putOnTop(windowId);
    endSpread();
    emit changed();
}

void SimulatedShell::minimizeWindow(int windowId)
{
    auto *w = byId(windowId);
    if (!w || w->minimized) return;
    m_hidden.remove(windowId);
    // The app stays active after minimizing its window.
    w->minimized = true;
    // Its dialogs wait in the Dock too, and come back with it.
    QList<int> dialogs;
    for (const auto &d : m_windows)
        if (parentOf(d.id) == windowId && !d.minimized) dialogs << d.id;
    for (const int d : dialogs) minimizeWindow(d);
    emit changed();
}

void SimulatedShell::restoreWindow(int windowId)
{
    const auto it = std::ranges::find(m_windows, windowId, &ShellWindow::id);
    if (it == m_windows.end()) return;
    const bool was = it->minimized;
    // A minimized window comes back on the Workspace you are looking at.
    if (was) it->workspace = m_workspace;
    it->minimized = false;
    std::rotate(it, it + 1, m_windows.end());
    const ShellWindow w = m_windows.back();
    QList<int> dialogs;
    for (const auto &d : m_windows)
        if (parentOf(d.id) == windowId && d.minimized) dialogs << d.id;
    for (const int d : dialogs) restoreWindow(d);
    if (!was) m_workspace = w.workspace;
    m_focused = w.appId;
    m_chosen = w.id;
    endSpread();
    emit changed();
}

void SimulatedShell::closeWindow(int windowId)
{
    const auto *w = byId(windowId);
    if (!w) return;
    const QString appId = w->appId;
    if (closeHeldBack(appId, {windowId})) return;
    std::erase_if(m_windows, [&](const ShellWindow &x) { return x.id == windowId; });
    if (appId == m_focused && !topWindowOf(appId)) focusTopmost();
    emit changed();
}

void SimulatedShell::moveWindow(int windowId, QPointF delta, std::optional<QPointF> at)
{
    auto *w = byId(windowId);
    if (!w || w->fullscreen) return;
    const bool fitted = w->zoomed || w->snap;
    QRectF r = w->rect.translated(delta);
    if (fitted && at && w->restoreRect) {
        const QSizeF size = w->restoreRect->size();
        const double along = std::clamp((at->x() - r.left()) / r.width(), 0.0, 1.0);
        r = QRectF(QPointF(at->x() - along * size.width(), r.top()), size);
    }
    // The title bar may not slide under the Pane.
    r.moveTop(std::max(r.top(), topLimit(r)));
    w->rect = r;
    w->zoomed = false;
    w->snap.reset();
    if (fitted) w->restoreRect.reset();
    emit changed();
}

void SimulatedShell::resizeWindow(int windowId, const QRectF &rect)
{
    auto *w = byId(windowId);
    if (!w || w->fullscreen) return;
    if (w->zoomed || w->snap) w->restoreRect.reset();
    w->rect = rect;
    w->zoomed = false;
    w->snap.reset();
    emit changed();
}

void SimulatedShell::toggleZoom(int windowId)
{
    auto *w = byId(windowId);
    if (!w || w->fullscreen) return;
    if (w->zoomed) {
        w->rect = reachable(w->restoreRect.value_or(w->rect));
        w->zoomed = false;
        w->restoreRect.reset();
    } else {
        if (!w->snap) w->restoreRect = w->rect;
        w->rect = workAreaOf(w->rect);
        w->zoomed = true;
        w->snap.reset();
    }
    raise(*w);
    emit changed();
}

void SimulatedShell::snapWindow(int windowId, std::optional<SnapZone> zone, std::optional<QRectF> on)
{
    auto *w = byId(windowId);
    if (!w || w->fullscreen) return;
    const bool fitted = w->zoomed || w->snap;
    if (!zone) {
        if (!fitted) return;
        w->rect = reachable(w->restoreRect.value_or(w->rect));
        w->restoreRect.reset();
    } else {
        const auto limits = sizeLimits(windowId);
        if (limits.fixed()) return;
        if (!fitted) w->restoreRect = w->rect;
        w->rect = zone->within(workAreaOf(on.value_or(w->rect)), limits);
    }
    w->zoomed = false;
    w->snap = zone;
    raise(*w);
    emit changed();
}

void SimulatedShell::toggleFullscreen(int windowId)
{
    auto *w = byId(windowId);
    if (!w) return;
    if (w->fullscreen) {
        w->rect = reachable(w->restoreRect.value_or(w->rect));
        w->fullscreen = false;
        w->restoreRect.reset();
    } else {
        // A zoomed or snapped window leaves fullscreen back to its former rect.
        const QRectF back = w->zoomed || w->snap ? w->restoreRect.value_or(w->rect) : w->rect;
        w->rect = screenOf(w->rect).rect;
        w->fullscreen = true;
        w->zoomed = false;
        w->snap.reset();
        w->restoreRect = back;
    }
    raise(*w);
    emit changed();
}

// ── screens ─────────────────────────────────────────────────────────────────

void SimulatedShell::setScreen(QSizeF screen, QRectF workArea)
{
    if (screen == m_screen && workArea == m_workArea) return;
    m_screen = screen;
    m_workArea = workArea;
    refit();
    emit changed();
}

void SimulatedShell::refit()
{
    for (auto &w : m_windows) {
        if (w.fullscreen) w.rect = screenOf(w.rect).rect;
        if (w.zoomed) w.rect = workAreaOf(w.rect);
        if (w.snap) w.rect = w.snap->within(workAreaOf(w.rect), sizeLimits(w.id));
    }
}

void SimulatedShell::setScreens(std::vector<ShellScreen> list)
{
    if (list.empty() || list == m_screens) return;
    std::vector<ShellScreen> before;
    for (const auto &w : m_windows) before.push_back(screenOf(w.rect));
    const QRectF oldPrimary = primaryScreen();
    const bool had = !m_screens.empty();
    m_screens = std::move(list);
    m_workArea.translate(primaryScreen().topLeft() - oldPrimary.topLeft());
    if (had) {
        for (std::size_t i = 0; i < m_windows.size(); ++i) {
            auto &w = m_windows[i];
            const auto it = std::ranges::find(m_screens, before[i].name, &ShellScreen::name);
            const QRectF now = it == m_screens.end() ? primaryScreen() : it->rect;
            const QPointF by = now.topLeft() - before[i].rect.topLeft();
            // One that fills its screen is measured again below.
            w.rect = w.fullscreen || w.zoomed || w.snap ? now : reachable(w.rect.translated(by));
            if (w.restoreRect) w.restoreRect->translate(by);
        }
    }
    refit();
    emit changed();
}

QRectF SimulatedShell::reachable(const QRectF &r) const
{
    if (m_screens.empty()) return r;
    const bool seen = std::ranges::any_of(m_screens, [&](const ShellScreen &s) {
        const QRectF bar = QRectF(r.left(), r.top(), r.width(), 30).intersected(s.rect);
        return bar.width() >= 60 && bar.height() >= 20;
    });
    if (seen && r.top() >= topLimit(r)) return r;
    const QRectF area = workAreaOf(r);
    return {QPointF(fit(r.left(), area.left(), area.right() - r.width()), fit(r.top(), area.top(), area.bottom() - r.height())), r.size()};
}

// ── Dock ────────────────────────────────────────────────────────────────────

void SimulatedShell::setPinned(const QString &appId, bool pinned)
{
    if (!pinned) m_pinned.removeAll(appId);
    else if (!m_pinned.contains(appId)) m_pinned << appId;
    emit changed();
}

void SimulatedShell::movePinned(const QString &appId, int toIndex)
{
    const auto from = m_pinned.indexOf(appId);
    if (from < 0) return;
    // `toIndex` counts what the Dock shows; an app that is not there (yet)
    // keeps its place next to the one before it.
    QStringList shown;
    for (const auto &id : m_pinned)
        if (id != appId && appById(id)) shown << id;
    const auto i = std::clamp<qsizetype>(toIndex, 0, shown.size());
    QStringList rest = m_pinned;
    rest.removeAt(from);
    const auto to = i == 0 ? 0 : rest.indexOf(shown[i - 1]) + 1;
    if (from == to) return;
    rest.insert(to, appId);
    m_pinned = rest;
    emit changed();
}

// ── menus ───────────────────────────────────────────────────────────────────

template<class Pred> void SimulatedShell::hide(Pred which)
{
    for (auto &w : m_windows) {
        if (w.minimized || !which(w)) continue;
        m_hidden.insert(w.id);
        w.minimized = true;
    }
}

bool SimulatedShell::anyHidden() const
{
    return std::ranges::any_of(m_windows, [&](const ShellWindow &w) { return w.minimized && m_hidden.contains(w.id); });
}

void SimulatedShell::performMenuAction(const QString &appId, const QString &actionId)
{
    if (actionId.startsWith("window:"_L1)) {
        const int id = QStringView(actionId).sliced(7).toInt();
        if (const auto *w = windowById(id)) w->minimized ? restoreWindow(id) : focusWindow(id);
        return;
    }
    if (dispatchToInProcessApp(appId, actionId)) return;
    const auto *w = appId == m_focused ? focusedWindow() : topWindowOf(appId);
    const auto top = w ? std::optional(w->id) : std::nullopt;

    if (actionId == "quit"_L1) return quit(appId);
    if (actionId == "new_window"_L1) {
        addWindow(appId);
        m_focused = appId;
        emit changed();
        return;
    }
    if (actionId == "bring_all_to_front"_L1) return activate(appId);
    if (actionId == "klara_settings"_L1) return launch(kSettingsAppId);
    if (actionId == "pod_store"_L1) return launch(u"store"_s);
    if (actionId == "hide"_L1) {
        hide([&](const ShellWindow &x) { return x.appId == appId; });
        focusTopmost();
        emit changed();
        return;
    }
    if (actionId == "hide_others"_L1) {
        hide([&](const ShellWindow &x) { return x.appId != appId; });
        emit changed();
        return;
    }
    if (actionId == "show_all"_L1) {
        for (auto &x : m_windows)
            if (m_hidden.contains(x.id)) x.minimized = false;
        m_hidden.clear();
        emit changed();
        return;
    }
    static const QHash<QString, void (*)(SimulatedShell &, int)> windowActions{
        {u"close_window"_s, [](SimulatedShell &s, int id) { s.closeWindow(id); }},
        {u"minimize"_s, [](SimulatedShell &s, int id) { s.minimizeWindow(id); }},
        {u"zoom"_s, [](SimulatedShell &s, int id) { s.toggleZoom(id); }},
        {u"snap_left"_s, [](SimulatedShell &s, int id) { s.snapTowards(id, Direction::Left); }},
        {u"snap_right"_s, [](SimulatedShell &s, int id) { s.snapTowards(id, Direction::Right); }},
        {u"enter_fullscreen"_s, [](SimulatedShell &s, int id) { s.toggleFullscreen(id); }},
    };
    if (const auto act = windowActions.value(actionId)) {
        if (top) act(*this, *top);
        return;
    }
    if (onAppAction && onAppAction(appId, actionId)) return;
    qInfo().noquote() << "[SimulatedShell] menu action" << actionId << "for" << appId << "(not simulated)";
}

// ── for real backends ───────────────────────────────────────────────────────

void SimulatedShell::putApp(AppEntry app)
{
    const auto it = std::ranges::find(m_catalog, app.id, &AppEntry::id);
    if (it == m_catalog.end()) m_catalog.push_back(std::move(app));
    else *it = std::move(app);
    emit changed();
}

std::optional<AppRunState> SimulatedShell::runStateOf(const QString &appId) const
{
    const auto it = std::ranges::find(m_running, appId, &std::pair<QString, AppRunState>::first);
    return it == m_running.end() ? std::nullopt : std::optional(it->second);
}

void SimulatedShell::setRunState(const QString &appId, std::optional<AppRunState> state)
{
    if (state == runStateOf(appId)) return;
    if (!state) {
        std::erase_if(m_running, [&](const auto &r) { return r.first == appId; });
        if (m_focused == appId) focusTopmost();
    } else if (auto *now = runState(appId)) {
        *now = *state;
    } else {
        m_running.emplace_back(appId, *state);
    }
    emit changed();
}

void SimulatedShell::setWindowRect(int windowId, const QRectF &rect)
{
    auto *w = byId(windowId);
    if (!w || w->rect == rect) return;
    w->rect = rect;
    emit changed();
}

// ── helpers ─────────────────────────────────────────────────────────────────

int SimulatedShell::addWindow(const QString &appId, const QString &title, std::optional<QRectF> rect)
{
    const int n = m_nextWindowId++;
    m_chosen.reset();
    const double cascade = (n % 8) * 30.0;
    const auto *app = appById(appId);
    ShellWindow w;
    w.id = n;
    w.appId = appId;
    w.title = !title.isEmpty() ? title : app ? app->name : appId;
    w.rect = rect ? reachable(*rect)
                  : QRectF(primaryScreen().topLeft() + QPointF(180 + cascade, 90 + cascade),
                           app && app->windowSize ? *app->windowSize : QSizeF(760, 470));
    w.workspace = m_workspace;
    m_windows.push_back(std::move(w));
    return n;
}

ShellWindow *SimulatedShell::byId(int id)
{
    const auto it = std::ranges::find(m_windows, id, &ShellWindow::id);
    return it == m_windows.end() ? nullptr : &*it;
}

AppRunState *SimulatedShell::runState(const QString &appId)
{
    const auto it = std::ranges::find(m_running, appId, &std::pair<QString, AppRunState>::first);
    return it == m_running.end() ? nullptr : &it->second;
}

void SimulatedShell::raise(ShellWindow &w)
{
    m_focused = w.appId;
    putOnTop(w.id); // `w` is another window from here on
}

void SimulatedShell::putOnTop(int id)
{
    m_chosen = id;
    QSet<int> seen{id};
    raiseWithDialogs(id, seen);
}

void SimulatedShell::raiseWithDialogs(int id, QSet<int> &seen)
{
    const auto it = std::ranges::find(m_windows, id, &ShellWindow::id);
    std::rotate(it, it + 1, m_windows.end());
    // Its dialogs come along and stay above it.
    QList<int> dialogs;
    for (const auto &d : m_windows)
        if (parentOf(d.id) == id) dialogs << d.id;
    for (const int d : dialogs) {
        if (seen.contains(d)) continue;
        seen.insert(d);
        raiseWithDialogs(d, seen);
    }
}

void SimulatedShell::focusTopmost()
{
    for (const auto &w : m_windows | std::views::reverse) {
        if (!w.minimized && w.workspace == m_workspace) {
            m_focused = w.appId;
            return;
        }
    }
    m_focused = kFilesAppId;
}

} // namespace nexit
