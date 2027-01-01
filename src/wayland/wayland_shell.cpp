#include "wayland_shell.h"

#include "desktop_apps.h"

#include <QDebug>
#include <QDir>
#include <QMouseEvent>
#include <QQuickWindow>
#include <QWaylandClient>
#include <QWaylandDrag>
#include <QWaylandQuickOutput>
#include <QWaylandSeat>

#include <algorithm>
#include <csignal>
#include <fcntl.h>
#include <sys/file.h>
#include <unistd.h>
#include <ranges>
#include <utility>

namespace nexit {

using namespace Qt::StringLiterals;
using namespace std::chrono_literals;

namespace {

/// "klara-0", or the next that no other compositor has. libwayland holds a
/// lock on the file beside the socket.
QByteArray freeSocketName()
{
    const QByteArray dir = qgetenv("XDG_RUNTIME_DIR");
    for (int i = 0; i < 32; ++i) {
        const QByteArray name = "klara-" + QByteArray::number(i);
        const int fd = ::open((dir + '/' + name + ".lock").constData(), O_RDWR | O_CLOEXEC);
        const bool taken = fd >= 0 && ::flock(fd, LOCK_EX | LOCK_NB) != 0;
        if (fd >= 0) ::close(fd);
        if (!taken) return name;
    }
    return "klara";
}

} // namespace

WaylandShell::WaylandShell(std::vector<AppEntry> catalog, QStringList pinned, const QString &styleDir, const QString &plugins)
    // Apps the shell draws itself are there at once.
    : SimulatedShell(std::move(catalog), std::move(pinned), 200ms), m_style(styleDir, plugins)
{
    // Klara Files opens its windows itself.
    while (!windows().empty()) SimulatedShell::closeWindow(windows().front().id);
    for (const auto &a : this->catalog())
        if (a.exec.isEmpty()) m_own.insert(a.id);
    m_compositor.setSocketName(freeSocketName());
    m_compositor.create();
    m_xdgDecorations = std::make_unique<XdgDecorations>(m_compositor.display());
    m_kdeDecorations = std::make_unique<KdeDecorations>(m_compositor.display());
    m_programs = std::make_unique<Programs>(&m_compositor);
    connect(m_programs.get(), &Programs::changed, this, &WaylandShell::readMenus);
    connect(m_programs.get(), &Programs::came, this, [this](ProgramLink *p) { p->send_restore(m_remembered.value(p->name)); });
    connect(m_programs.get(), &Programs::remembered, this, [this](const QString &app, const QString &state) { m_remembered[app] = state; });
    connect(m_programs.get(), &Programs::settingsWanted, this, &ShellController::settingsWanted);
    connect(m_programs.get(), &Programs::trashChanged, this, [this](const ProgramLink *p, bool full) {
        if (p->name != kFilesAppId || std::exchange(m_trashFull, full) == full) return;
        emit changed();
    });
    connect(m_programs.get(), &Programs::chosen, this, [this](const ProgramLink *p, uint number, const QString &path) {
        if (p->name != kFilesAppId) return;
        if (const auto it = m_choosing.find(number); it != m_choosing.end()) {
            const auto done = std::move(it->second);
            m_choosing.erase(it);
            done(path);
        }
    });
    auto *drag = m_compositor.defaultSeat()->drag();
    connect(drag, &QWaylandDrag::dragStarted, this, [this] {
        m_dragging = true;
        emit dragChanged();
    });
    connect(drag, &QWaylandDrag::iconChanged, this, &WaylandShell::dragChanged);
    connect(m_programs.get(), &Programs::gone, this, [this](const QString &app) {
        if (app == kFilesAppId) filesEnded();
        if (const auto *a = appById(app); a && !hasWindow(app) && !tracked(app) && !a->persistent) setRunState(app, std::nullopt);
        readMenus();
    });
    connect(m_programs.get(), &Programs::raiseWanted, this, [this](const QWaylandSurface *surface) {
        for (const auto &c : m_clients)
            if (const auto *w = c->surface() == surface ? windowById(c->windowId) : nullptr) return w->minimized ? restoreWindow(w->id) : focusWindow(w->id);
    });
    connect(&m_xdg, &QWaylandXdgShell::toplevelCreated, this, &WaylandShell::addToplevel);
    connect(&m_xdg, &QWaylandXdgShell::popupCreated, this, &WaylandShell::addPopup);
    connect(this, &ShellController::changed, this, &WaylandShell::sync);
    qInfo().noquote() << "klara: programs connect to" << m_compositor.socketName();
}

WaylandShell::~WaylandShell()
{
    disconnect(this, &ShellController::changed, this, nullptr);
    for (auto *p : m_processes.keys()) {
        p->disconnect(this);
        p->terminate();
    }
}

void WaylandShell::setWindow(QQuickWindow *window)
{
    auto *output = new QWaylandQuickOutput(&m_compositor, window);
    output->setParent(window);
    output->setSizeFollowsWindow(true);
    output->setScaleFactor(std::max(1, qCeil(window->devicePixelRatio())));
    m_compositor.setDefaultOutput(output);
    window->installEventFilter(this);
}

// ── clients ─────────────────────────────────────────────────────────────────

Client *WaylandShell::clientOf(int windowId) const
{
    const auto it = std::ranges::find(m_clients, windowId, [](const auto &c) { return c->windowId; });
    return windowId < 0 || it == m_clients.end() ? nullptr : it->get();
}

double WaylandShell::barOf(const ShellWindow &w) const
{
    const auto *c = clientOf(w.id);
    return w.fullscreen || (c && c->ownBar()) ? 0 : kTitleBar;
}

/// Puts the menus of the programs where those of the other apps are.
void WaylandShell::readMenus()
{
    for (const auto &a : catalog()) {
        const auto *p = m_programs->program(a.id);
        if (!p && !a.programMenus) continue;
        AppEntry now = a;
        now.programMenus = p ? p->menus : std::nullopt;
        now.hasSettings = p && p->settings;
        putApp(now);
    }
    emit changed();
}

void WaylandShell::addToplevel(QWaylandXdgToplevel *toplevel, QWaylandXdgSurface *xdg)
{
    auto *c = m_clients.emplace_back(std::make_unique<Client>(this, toplevel, xdg)).get();
    // It may choose its size.
    toplevel->sendConfigure(QSize(0, 0), QList<QWaylandXdgToplevel::State>());

    const auto show = [this, c] {
        if (!c->surface()) return;
        if (isDesktop(*c)) return setDesktop(c->surface()->hasContent() ? c : nullptr);
        if (c->surface()->hasContent() && c->windowId < 0) map(c);
        else if (!c->surface()->hasContent() && c->windowId >= 0) unmap(c);
    };
    const auto end = [this, c] {
        const auto it = std::ranges::find(m_clients, c, [](const auto &x) { return x.get(); });
        if (it == m_clients.end()) return;
        if (m_desktop == c) setDesktop(nullptr);
        unmap(c);
        // The items of its window still show its last picture.
        it->release()->deleteLater();
        m_clients.erase(std::ranges::find_if(m_clients, [](const auto &x) { return !x; }));
    };
    connect(xdg->surface(), &QWaylandSurface::hasContentChanged, c, show);
    connect(xdg->surface(), &QWaylandSurface::surfaceDestroyed, c, end);
    connect(toplevel, &QObject::destroyed, c, end);

    connect(c, &Client::geometryChanged, c, [this, c] { adoptSize(c); });
    connect(toplevel, &QWaylandXdgToplevel::titleChanged, c, [this, c] { if (c->windowId >= 0) setWindowTitle(c->windowId, c->toplevel->title()); });
    const auto limits = [this, c] { if (c->windowId >= 0) emit changed(); };
    connect(toplevel, &QWaylandXdgToplevel::minSizeChanged, c, limits);
    connect(toplevel, &QWaylandXdgToplevel::maxSizeChanged, c, limits);
    connect(toplevel, &QWaylandXdgToplevel::parentToplevelChanged, c, limits);

    connect(toplevel, &QWaylandXdgToplevel::startMove, c, [c] { c->drag = std::pair(0, 0); });
    connect(toplevel, &QWaylandXdgToplevel::startResize, c, [c](QWaylandSeat *, Qt::Edges e) {
        c->drag = std::pair(e & Qt::LeftEdge ? -1 : e & Qt::RightEdge ? 1 : 0, e & Qt::TopEdge ? -1 : e & Qt::BottomEdge ? 1 : 0);
    });
    const auto zoom = [this, c](bool on) { if (const auto *w = windowById(c->windowId); w && w->zoomed != on) toggleZoom(w->id); };
    connect(toplevel, &QWaylandXdgToplevel::setMaximized, c, [=] { zoom(true); });
    connect(toplevel, &QWaylandXdgToplevel::unsetMaximized, c, [=] { zoom(false); });
    const auto fill = [this, c](bool on) { if (const auto *w = windowById(c->windowId); w && w->fullscreen != on) toggleFullscreen(w->id); };
    connect(toplevel, &QWaylandXdgToplevel::setFullscreen, c, [=] { fill(true); });
    connect(toplevel, &QWaylandXdgToplevel::unsetFullscreen, c, [=] { fill(false); });
    connect(toplevel, &QWaylandXdgToplevel::setMinimized, c, [this, c] { if (c->windowId >= 0) minimizeWindow(c->windowId); });
    show();
}

void WaylandShell::addPopup(QWaylandXdgPopup *popup, QWaylandXdgSurface *surface)
{
    auto p = std::make_unique<ClientPopup>();
    p->popup = popup;
    p->xdg = surface;
    p->parentXdg = popup->parentXdgSurface();
    p->surface = surface->surface();
    for (const auto &c : m_clients) {
        const auto all = c->popups();
        const bool below = std::ranges::any_of(all, [&](QObject *o) { return static_cast<ClientPopup *>(o)->xdg == p->parentXdg; });
        if (c->xdg == p->parentXdg || below) return c->addPopup(std::move(p));
    }
}

/// The program we started, else the app with that id, else a new one made up
/// from what the window says.
QString WaylandShell::appFor(const Client &c)
{
    for (const auto &[process, id] : m_processes.asKeyValueRange())
        if (process->processId() == c.pid) return id;
    const QString said = c.toplevel->appId(), title = c.toplevel->title();
    // Nobody passes for an app the shell draws itself.
    const bool taken = m_own.contains(said);
    if (!taken && !said.isEmpty()) {
        for (const auto &a : catalog())
            if (a.id.compare(said, Qt::CaseInsensitive) == 0 || a.windowClass.compare(said, Qt::CaseInsensitive) == 0) return a.id;
    }
    AppEntry a;
    a.id = said.isEmpty() || taken ? u"client.%1"_s.arg(c.pid) : said;
    a.name = !title.isEmpty() ? title : !said.isEmpty() ? said.section(u'.', -1) : u"App"_s;
    a.iconName = said.isEmpty() ? u"application-x-executable"_s : said;
    putApp(a);
    return a.id;
}

void WaylandShell::map(Client *c)
{
    c->setLink(m_programs->window(c->surface()));
    const QString app = appFor(*c);
    const double bar = c->ownBar() ? 0 : kTitleBar;
    QSizeF size = c->geometry().size();
    c->size = size.toSize(); // another one gets a configure
    if (size.isEmpty()) size = {760, 470};

    // A dialog appears over its window, the rest one beside the other.
    const ShellWindow *over = nullptr;
    for (const auto &x : m_clients)
        if (c->toplevel->parentToplevel() && x->toplevel == c->toplevel->parentToplevel()) over = windowById(x->windowId);
    const QRectF area = over ? workAreaOf(over->rect) : workArea();
    // No larger than the free part of the screen, if the program can shrink.
    const QSizeF min = c->toplevel->minSize();
    size = {std::max(std::min(size.width(), area.width()), min.width()), std::max(std::min(size.height() + bar, area.height()), min.height() + bar)};
    const auto open = std::ranges::count_if(m_clients, [](const auto &x) { return x->windowId >= 0; });
    const double cascade = over || c->isPanel() ? 0 : open % 8 * 30.0;
    const double x = over ? over->rect.center().x() - size.width() / 2 : area.center().x() - size.width() / 2 + cascade;
    const double y = over ? over->rect.top() + std::max(0.0, (over->rect.height() - size.height()) / 3) : area.top() + (area.height() - size.height()) / 3 + cascade;
    const auto fit = [](double v, double lo, double hi) { return std::max(lo, std::min(v, hi)); };
    const QRectF rect(QPointF(fit(x, area.left(), over ? area.right() - size.width() : area.right() - 100),
                              fit(y, area.top(), over ? area.bottom() - size.height() : area.bottom() - 60)), size);
    // First the id: openWindow tells everybody about the window.
    c->windowId = nextWindowId();
    // Its first window ends the bounce.
    setRunState(app, AppRunState::Running);
    c->fromDesktop = m_desktopActive;
    const int before = app == focusedAppId() ? -1 : focusedWindowId();
    openWindow(app, c->toplevel->title(), rect);
    // A panel of a program in the background does not take the keyboard.
    if (c->isPanel() && before >= 0) focusWindow(before);
}

void WaylandShell::unmap(Client *c)
{
    const int id = std::exchange(c->windowId, -1);
    c->leave();
    const auto *w = windowById(id);
    if (!w) return;
    const QString app = w->appId;
    const bool back = c->isPanel() && c->fromDesktop && focusedWindowId() == id;
    SimulatedShell::closeWindow(id);
    if (back) focusDesktop();
    // Without windows and without a process we know it is gone.
    if (const auto *a = appById(app); !hasWindow(app) && !tracked(app) && !(a && a->persistent)) setRunState(app, std::nullopt);
}

/// The program chose another size itself.
void WaylandShell::adoptSize(Client *c)
{
    const auto *w = windowById(c->windowId);
    if (!w || w->fullscreen || c->geometry().isEmpty()) return;
    // While a resize is on its way it still draws the sizes before.
    if (c->sizeSent.isValid() && c->sizeSent.elapsed() < 400) return;
    const QSizeF now(c->geometry().width(), c->geometry().height() + barOf(*w));
    if (std::abs(now.width() - w->rect.width()) < 1 && std::abs(now.height() - w->rect.height()) < 1) return;
    c->size = c->geometry().size();
    setWindowRect(w->id, QRectF(w->rect.topLeft(), now));
}

/// Sizes, states and the keyboard follow from the model.
void WaylandShell::sync()
{
    if (m_syncing) return;
    m_syncing = true;
    const bool desktopBefore = m_desktopActive;
    delete m_attention.take(focusedAppId());
    const auto *top = focusedWindow();
    if (const int now = top ? top->id : -1; std::exchange(m_lastFocused, now) != now && now >= 0 && !m_turningToDesktop) m_desktopActive = false;
    if (focusedAppId() != kFilesAppId) m_desktopActive = false;
    else if (!top) m_desktopActive = true; // nobody else wants the keys
    const auto *focused = shellTakesKeyboard() || m_desktopActive ? nullptr : top;
    for (const auto &c : m_clients) {
        const auto *w = windowById(c->windowId);
        if (!w || !c->toplevel) continue;
        const QSize size(qRound(w->rect.width()), qRound(w->rect.height() - barOf(*w)));
        QList<QWaylandXdgToplevel::State> states;
        if (w->zoomed) states << QWaylandXdgToplevel::MaximizedState;
        if (w->fullscreen) states << QWaylandXdgToplevel::FullscreenState;
        if (w == focused) states << QWaylandXdgToplevel::ActivatedState;
        if (size.isEmpty() || (size == c->size && states == c->states)) continue;
        if (size != c->size) c->sizeSent.start();
        c->size = size;
        c->states = states;
        c->toplevel->sendConfigure(size, states);
    }
    const auto *client = focused ? clientOf(focused->id) : m_desktopActive && !shellTakesKeyboard() ? m_desktop.get() : nullptr;
    sizeDesktop();
    auto *surface = client ? client->surface() : nullptr;
    if (auto *seat = m_compositor.defaultSeat(); seat->keyboardFocus() != surface) seat->setKeyboardFocus(surface);
    m_syncing = false;
    // Whoever listens may have read the old value already.
    if (m_desktopActive != desktopBefore) emit changed();
}

bool WaylandShell::eventFilter(QObject *watched, QEvent *event)
{
    if (event->type() == QEvent::MouseButtonPress) {
        // A click beside a menu closes it. First whoever is below it hears of
        // the click and says so.
        m_pressed = nullptr;
        QMetaObject::invokeMethod(this, [this] {
            for (const auto &c : m_clients)
                if (c.get() != m_pressed) c->dismissPopups();
        }, Qt::QueuedConnection);
    }
    if (m_dragging && (event->type() == QEvent::MouseMove || event->type() == QEvent::MouseButtonRelease)) {
        m_dragPoint = static_cast<QMouseEvent *>(event)->scenePosition();
        emit dragMoved();
        if (event->type() == QEvent::MouseButtonRelease) {
            emit dropped();
            // Whoever has the pointer hears of it next.
            QMetaObject::invokeMethod(this, [this] {
                m_dragging = false;
                emit dragChanged();
            }, Qt::QueuedConnection);
        }
    }
    return SimulatedShell::eventFilter(watched, event);
}

// ── Klara Files and the desktop ─────────────────────────────────────────────

/// Only the file manager has a place below the windows.
bool WaylandShell::isDesktop(const Client &c) const
{
    const auto *link = m_programs->window(c.surface());
    const auto *files = m_programs->program(kFilesAppId);
    return link && link->desktop && files && files->resource()->client() == c.surface()->client()->client();
}

void WaylandShell::setDesktop(Client *c)
{
    if (m_desktop == c) return;
    if (c) c->setLink(m_programs->window(c->surface()));
    m_desktop = c;
    emit desktopChanged();
    sync();
}

/// As large as the screen; the icons keep clear of Pane and Dock.
void WaylandShell::sizeDesktop()
{
    if (!m_desktop || !m_desktop->toplevel) return;
    const QSize size = screenSize().toSize();
    QList<QWaylandXdgToplevel::State> states;
    if (m_desktopActive && !shellTakesKeyboard()) states << QWaylandXdgToplevel::ActivatedState;
    if (size == m_desktop->size && states == m_desktop->states) return;
    if (size != m_desktop->size) m_desktop->sendFreeArea(workArea().adjusted(8, 14, -8, -12).toRect());
    m_desktop->size = size;
    m_desktop->states = states;
    m_desktop->toplevel->sendConfigure(size, states);
}

void WaylandShell::setScreen(QSizeF screen, QRectF workArea)
{
    if (m_desktop) m_desktop->size = {}; // the free part may be all that changes
    SimulatedShell::setScreen(screen, workArea);
    sync();
}

void WaylandShell::focusDesktop()
{
    const bool was = std::exchange(m_desktopActive, true);
    m_turningToDesktop = true;
    SimulatedShell::focusDesktop();
    if (!was) emit changed();
    m_turningToDesktop = false;
}

void WaylandShell::focusWindow(int windowId)
{
    const bool was = std::exchange(m_desktopActive, false);
    SimulatedShell::focusWindow(windowId);
    if (was) emit changed();
}

void WaylandShell::pressed(Client *client)
{
    m_pressed = client;
    if (client == m_desktop) focusDesktop();
    else if (client->windowId >= 0 && (m_desktopActive || focusedWindowId() != client->windowId)) focusWindow(client->windowId);
}

QWaylandSurface *WaylandShell::dragIcon() const { return m_dragging ? m_compositor.defaultSeat()->drag()->icon() : nullptr; }

void WaylandShell::startFiles()
{
    const auto *app = appById(kFilesAppId);
    if (!app || app->exec.isEmpty()) {
        qWarning() << "klara: Klara Files is not installed; there are no icons on the desktop";
        return;
    }
    if (tracked(kFilesAppId)) return;
    m_filesStarted.start();
    spawn(AppEntry(*app));
}

/// The desktop is not left without icons; but what cannot run is not tried
/// for ever.
void WaylandShell::filesEnded()
{
    if (tracked(kFilesAppId)) return; // the other sign of it is still to come
    for (auto &[number, done] : std::exchange(m_choosing, {})) done({});
    m_filesFailed = m_filesStarted.isValid() && m_filesStarted.elapsed() < 20'000 ? m_filesFailed + 1 : 0;
    if (m_filesFailed > 3) {
        qWarning() << "klara: Klara Files keeps ending; it is not started again";
        return;
    }
    QTimer::singleShot(1s, this, &WaylandShell::startFiles);
}

void WaylandShell::openFile(const QString &path, bool reveal)
{
    if (auto *p = m_programs->program(kFilesAppId)) return p->send_open(path, reveal);
    const auto *app = appById(kFilesAppId);
    if (!app || app->exec.isEmpty()) return;
    run(app->exec + (reveal ? QStringList{u"--reveal"_s, path} : QStringList{path}), QDir::homePath());
}

void WaylandShell::chooseFile(const QString &title, const QString &accept, const QStringList &types, std::function<void(const QString &)> done)
{
    auto *p = m_programs->program(kFilesAppId);
    if (!p) return done({});
    m_choosing[++m_choices] = std::move(done);
    p->send_choose(m_choices, title, accept, types.join(u','));
}

// ── rules for windows ───────────────────────────────────────────────────────

SizeLimits WaylandShell::sizeLimits(int windowId) const
{
    const auto *c = clientOf(windowId);
    if (!c || !c->toplevel) return SimulatedShell::sizeLimits(windowId);
    const QSizeF min = c->toplevel->minSize(), max = c->toplevel->maxSize();
    if (const auto *own = windowById(windowId); own && c->isPanel()) return {own->rect.size(), own->rect.size()};
    const double w = std::max(min.width(), 160.0), h = std::max(min.height(), 60.0);
    const auto limit = [](double v, double least) { return v <= 0 || v >= 1e6 ? kInfinity : std::max(least, v); };
    const double bar = c->ownBar() ? 0 : kTitleBar;
    return {{w, h + bar}, {limit(max.width(), w), limit(max.height(), h) + bar}};
}

std::optional<int> WaylandShell::parentOf(int windowId) const
{
    const auto *c = clientOf(windowId);
    if (!c || !c->toplevel || !c->toplevel->parentToplevel()) return std::nullopt;
    for (const auto &p : m_clients)
        if (p->toplevel == c->toplevel->parentToplevel() && p->windowId >= 0) return p->windowId;
    return std::nullopt;
}

void WaylandShell::requestAttention(const QString &appId)
{
    if (appId == focusedAppId() || m_attention.contains(appId)) return;
    // A few hops, not an endless dance.
    auto *timer = new QTimer(this);
    timer->setSingleShot(true);
    connect(timer, &QTimer::timeout, this, [this, appId] {
        m_attention.take(appId)->deleteLater();
        emit changed();
    });
    m_attention.insert(appId, timer);
    timer->start(3s);
    emit changed();
}

// ── programs ────────────────────────────────────────────────────────────────

bool WaylandShell::hasWindow(const QString &appId) const
{
    return std::ranges::contains(windows(), appId, &ShellWindow::appId);
}

bool WaylandShell::tracked(const QString &appId) const
{
    return m_programs->program(appId) || std::ranges::contains(m_processes, appId);
}

QProcessEnvironment WaylandShell::environment() const
{
    auto env = m_style.environment();
    env.insert(u"WAYLAND_DISPLAY"_s, QString::fromUtf8(m_compositor.socketName()));
    env.insert(u"XDG_SESSION_TYPE"_s, u"wayland"_s);
    env.insert(u"XDG_CURRENT_DESKTOP"_s, u"Klara"_s);
    env.remove(u"DISPLAY"_s); // an X server here would show it outside
    return env;
}

bool WaylandShell::run(const QStringList &argv, const QString &dir)
{
    QProcess p;
    p.setProgram(argv.first());
    p.setArguments(argv.mid(1));
    p.setProcessEnvironment(environment());
    p.setWorkingDirectory(dir);
    return p.startDetached();
}

void WaylandShell::spawn(const AppEntry &app)
{
    auto *p = new QProcess(this);
    p->setProcessEnvironment(environment());
    p->setProcessChannelMode(QProcess::ForwardedChannels);
    p->setWorkingDirectory(QDir(app.workingDir).exists() && !app.workingDir.isEmpty() ? app.workingDir : QDir::homePath());
    m_processes.insert(p, app.id);
    const QString id = app.id;
    const auto ended = [this, p, id] {
        if (m_processes.remove(p) == 0) return;
        p->deleteLater();
        if (id == kFilesAppId) return filesEnded();
        if (!tracked(id) && !hasWindow(id)) setRunState(id, std::nullopt);
    };
    connect(p, &QProcess::finished, this, ended);
    connect(p, &QProcess::errorOccurred, this, [=](QProcess::ProcessError e) {
        if (e != QProcess::FailedToStart) return;
        qWarning().noquote() << "klara: cannot start" << id << p->errorString();
        ended();
    });
    // Give up the bounce if no window shows up.
    QTimer::singleShot(20s, p, [this, id] {
        if (runStateOf(id) == AppRunState::Launching) setRunState(id, std::nullopt);
    });
    p->start(app.exec.first(), app.exec.mid(1));
}

void WaylandShell::launch(const QString &appId)
{
    const auto *app = appById(appId);
    if (!app || app->exec.isEmpty() || runStateOf(appId)) return SimulatedShell::launch(appId);
    setRunState(appId, AppRunState::Launching);
    spawn(AppEntry(*app));
}

void WaylandShell::activate(const QString &appId)
{
    // All its windows are closed: a new instance.
    const auto *app = appById(appId);
    if (app && !app->exec.isEmpty() && runStateOf(appId) == AppRunState::Running && !hasWindow(appId)) {
        if (auto *p = m_programs->program(appId)) return p->send_reopen();
        if (app->persistent && tracked(appId)) return; // it is starting
        return spawn(AppEntry(*app));
    }
    SimulatedShell::activate(appId);
}

void WaylandShell::closeWindow(int windowId)
{
    // The window goes when the program takes it away; it may ask first.
    if (auto *c = clientOf(windowId); c && c->toplevel) c->toplevel->sendClose();
    else SimulatedShell::closeWindow(windowId);
}

void WaylandShell::quit(const QString &appId)
{
    if (auto *p = m_programs->program(appId)) return p->send_quit();
    bool any = false;
    for (const auto &c : m_clients) {
        const auto *w = windowById(c->windowId);
        if (!w || w->appId != appId || !c->toplevel) continue;
        c->toplevel->sendClose();
        any = true;
    }
    if (!any) SimulatedShell::quit(appId);
}

void WaylandShell::forceQuit(const QString &appId)
{
    QSet<qint64> pids;
    for (const auto &c : m_clients)
        if (const auto *w = windowById(c->windowId); w && w->appId == appId) pids << c->pid;
    for (const auto &[process, id] : m_processes.asKeyValueRange())
        if (id == appId) pids << process->processId();
    if (pids.isEmpty()) return SimulatedShell::forceQuit(appId); // drawn by the shell
    // Its windows go when the connections end.
    for (const auto pid : pids)
        if (pid > 1 && pid != QCoreApplication::applicationPid()) ::kill(static_cast<pid_t>(pid), SIGKILL);
}

void WaylandShell::performMenuAction(const QString &appId, const QString &actionId)
{
    const auto *app = appById(appId);
    const auto *w = topWindowOf(appId);
    if (auto *p = m_programs->program(appId)) {
        static const QSet<QString> ours{u"about"_s, u"help"_s, u"quit"_s, u"minimize"_s, u"zoom"_s, u"snap_left"_s, u"snap_right"_s,
                                        u"enter_fullscreen"_s, u"hide"_s, u"hide_others"_s, u"show_all"_s, u"bring_all_to_front"_s};
        if (!ours.contains(actionId) && !actionId.startsWith("window:"_L1)) return p->send_action(actionId);
    }
    if (app && actionId == "new_window"_L1) {
        if (!app->exec.isEmpty()) return spawn(AppEntry(*app));
        if (w && clientOf(w->id)) return; // we cannot open one for it
    }
    if (w && clientOf(w->id) && sendShortcut(appId, actionId)) return;
    SimulatedShell::performMenuAction(appId, actionId);
}

/// The standard Edit menu, in the keys of a program that has no menu for us.
bool WaylandShell::sendShortcut(const QString &appId, const QString &actionId)
{
    static const QHash<QString, std::pair<Qt::Key, bool>> keys{
        {u"undo"_s, {Qt::Key_Z, false}}, {u"redo"_s, {Qt::Key_Z, true}}, {u"cut"_s, {Qt::Key_X, false}},
        {u"copy"_s, {Qt::Key_C, false}}, {u"paste"_s, {Qt::Key_V, false}}, {u"select_all"_s, {Qt::Key_A, false}}};
    const auto it = keys.constFind(actionId);
    if (it == keys.cend()) return false;
    auto [key, shift] = *it;
    if (appById(appId)->terminal) {
        // Ctrl+C ends what runs in a terminal.
        if (actionId != "copy"_L1 && actionId != "paste"_L1) return false;
        shift = true;
    }
    auto *seat = m_compositor.defaultSeat();
    sync(); // the menu had the keyboard
    std::vector<int> chord{Qt::Key_Control};
    if (shift) chord.push_back(Qt::Key_Shift);
    chord.push_back(key);
    for (const int k : chord) seat->sendKeyEvent(k, true);
    for (const int k : chord | std::views::reverse) seat->sendKeyEvent(k, false);
    return true;
}

} // namespace nexit
