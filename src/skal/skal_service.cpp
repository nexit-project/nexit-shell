#include "skal_service.h"

#include <QClipboard>
#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QLocalSocket>

#include <algorithm>
#include <utility>

namespace nexit {

using namespace Qt::StringLiterals;

namespace {
SkalService *s_instance = nullptr;
}

SkalService::SkalService(ShellController *shell, const QString &settingsFile, SkalSession::MakeLink link, QObject *parent)
    : QObject(parent), m_shell(shell), m_settings(settingsFile), m_link(std::move(link))
{
    s_instance = this;
    QQmlEngine::setObjectOwnership(&m_settings, QQmlEngine::CppOwnership);
    shell->registerMenuHandler(kSkalAppId, [this](const QString &action) { return onMenu(action); });
    shell->registerMenuState(kSkalAppId, [this](const QString &action) -> std::optional<MenuItemState> {
        if (const auto *w = top()) return MenuItemState{.enabled = w->can(action)};
        static const QSet<QString> always{u"new_window"_s, u"new_tab"_s, u"settings"_s, u"about"_s, u"help"_s, u"quit"_s, u"show_all"_s, u"hide_others"_s};
        return MenuItemState{.enabled = always.contains(action)};
    });
    shell->registerCloseGuard(kSkalAppId, [this](const QList<int> &ids) { return guard(ids); });
    shell->openTerminal = [this](const QString &dir) { open(dir); };
    connect(shell, &ShellController::changed, this, &SkalService::onShell);
    connect(&m_server, &QLocalServer::newConnection, this, [this] {
        while (auto *socket = m_server.nextPendingConnection()) onCommand(socket);
    });
    onShell();
}

SkalService::~SkalService()
{
    m_shell->unregisterMenuHandler(kSkalAppId);
    m_shell->unregisterMenuState(kSkalAppId);
    m_shell->unregisterCloseGuard(kSkalAppId);
    m_shell->openTerminal = {};
    if (s_instance == this) s_instance = nullptr;
}

SkalService *SkalService::create(QQmlEngine *, QJSEngine *)
{
    QQmlEngine::setObjectOwnership(s_instance, QQmlEngine::CppOwnership);
    return s_instance;
}

// MARK: windows

std::unique_ptr<SkalSession> SkalService::session(TerminalJob job)
{
    return std::make_unique<SkalSession>(std::move(job), m_settings.scrollback(), m_link);
}

std::unique_ptr<SkalSession> SkalService::sessionIn(const QString &dir)
{
    return session({.argv = {}, .dir = dir, .environment = m_shell->environment()});
}

void SkalService::onShell()
{
    for (const auto &w : m_shell->windows()) {
        if (w.appId != kSkalAppId || m_windows.contains(w.id)) continue;
        const int id = w.id;
        auto first = m_opening ? session(*std::exchange(m_opening, std::nullopt)) : sessionIn({});
        auto window = std::make_unique<SkalWindow>(&m_settings, [this](const QString &dir) { return sessionIn(dir); }, std::move(first));
        QQmlEngine::setObjectOwnership(window.get(), QQmlEngine::CppOwnership);
        window->close = [this, id] { m_shell->closeWindow(id); };
        window->openWindow = [this](const QString &dir) { open(dir); };
        window->otherwise = [this](const QString &action) { m_shell->performMenuAction(kSkalAppId, action); };
        const auto name = [this, id, s = window.get()] {
            if (const auto *there = m_shell->windowById(id); there && there->title != s->title()) m_shell->setWindowTitle(id, s->title());
        };
        connect(window.get(), &SkalWindow::changed, this, name);
        m_windows[id] = std::move(window);
        QMetaObject::invokeMethod(m_windows[id].get(), name, Qt::QueuedConnection);
        break; // the list may have changed; another signal comes for the rest
    }
    for (const auto &[id, window] : m_windows)
        if (!m_shell->windowById(id))
            for (auto *s : window->sessions()) s->hangUp(); // the picture stays while it fades
}

SkalWindow *SkalService::windowFor(int windowId) const
{
    const auto it = m_windows.find(windowId);
    return it == m_windows.end() ? nullptr : it->second.get();
}

void SkalService::release(int windowId)
{
    if (const auto it = m_windows.find(windowId); it != m_windows.end() && !m_shell->windowById(windowId)) {
        it->second.release()->deleteLater();
        m_windows.erase(it);
    }
}

SkalWindow *SkalService::open(TerminalJob job)
{
    m_opening = std::move(job);
    const int id = m_shell->openWindow(kSkalAppId);
    m_opening.reset();
    return windowFor(id);
}

SkalWindow *SkalService::top() const
{
    const auto *w = m_shell->topWindowOf(kSkalAppId);
    return w ? windowFor(w->id) : nullptr;
}

bool SkalService::onMenu(const QString &action)
{
    if (auto *w = top()) return w->perform(action);
    if (action != "new_tab"_L1 && action != "new_window"_L1 && action != "settings"_L1) return false;
    auto *w = open(QString());
    if (w && action == "settings"_L1) w->perform(action);
    return true;
}

bool SkalService::guard(const QList<int> &ids)
{
    QList<int> asking;
    for (const int id : ids)
        if (auto *w = windowFor(id); w && !w->mayClose()) asking << id;
    if (asking.isEmpty()) return false;
    // The question is on the window: show it. The others can go already.
    for (const int id : ids)
        if (!asking.contains(id)) m_shell->closeWindow(id);
    if (const auto *w = m_shell->windowById(asking.last())) w->minimized ? m_shell->restoreWindow(w->id) : m_shell->focusWindow(w->id);
    return true;
}

// MARK: menu

QVariantList SkalService::contextMenu(SkalWindow *window, const QString &link) const
{
    std::vector<MenuEntry> items;
    if (!link.isEmpty()) items = {MenuAction{u"open_link"_s, u"Open Link"_s}, MenuAction{u"copy_link"_s, u"Copy Link"_s}, MenuDivider{}};
    const auto add = [&](const QString &id, const QString &label, const QString &keys) { items.emplace_back(MenuAction{id, label, keys, window->can(id)}); };
    add(u"copy"_s, u"Copy"_s, u"Ctrl+Shift+C"_s);
    add(u"paste"_s, u"Paste"_s, u"Ctrl+Shift+V"_s);
    add(u"select_all"_s, u"Select All"_s, u"Ctrl+Shift+A"_s);
    items.emplace_back(MenuDivider{});
    add(u"clear"_s, u"Clear to Start"_s, u"Ctrl+Shift+K"_s);
    items.emplace_back(MenuDivider{});
    add(u"split_right"_s, u"Split Right"_s, u"Ctrl+Shift+E"_s);
    add(u"split_down"_s, u"Split Down"_s, u"Ctrl+Shift+O"_s);
    add(u"close_pane"_s, u"Close"_s, u"Ctrl+Shift+W"_s);
    items.emplace_back(MenuDivider{});
    add(u"settings"_s, u"Settings…"_s, u"Ctrl+,"_s);
    return toVariant(items);
}

void SkalService::contextAction(SkalWindow *window, const QString &id, const QString &link)
{
    if (id == "open_link"_L1) openLink(link);
    else if (id == "copy_link"_L1) QGuiApplication::clipboard()->setText(link);
    else if (window) window->act(id);
}

void SkalService::openLink(const QString &url)
{
    if (linkOpener) linkOpener(url);
    else m_shell->run({u"xdg-open"_s, url}, QDir::homePath());
}

// MARK: the `skal` command

bool SkalService::listen(QString path)
{
    if (path.isEmpty()) {
        const QString runtime = qEnvironmentVariable("XDG_RUNTIME_DIR");
        if (!runtime.startsWith(u'/')) return false;
        path = runtime + "/klara-skal-"_L1 + m_shell->environment().value(u"WAYLAND_DISPLAY"_s) + ".sock"_L1;
    }
    QLocalSocket other;
    other.connectToServer(path);
    if (other.waitForConnected(200)) return false; // that of another Klara
    QLocalServer::removeServer(path);
    m_server.setSocketOptions(QLocalServer::UserAccessOption);
    if (m_server.listen(path)) return true;
    qWarning("Skal: no socket: %s", qPrintable(m_server.errorString()));
    return false;
}

/// It sends, each with a 0 after it: the folder, the number of words, the words
/// and the environment; an empty one ends it. It gets the exit status.
void SkalService::onCommand(QLocalSocket *socket)
{
    connect(socket, &QLocalSocket::disconnected, socket, &QObject::deleteLater);
    connect(socket, &QLocalSocket::readyRead, this, [this, socket] {
        QByteArray all = socket->property("request").toByteArray() + socket->readAll();
        socket->setProperty("request", all);
        if (all.size() > 1 << 22) return socket->abort();
        if (!all.endsWith(QByteArrayView("\0\0", 2))) return;
        socket->disconnect(this);
        all.chop(2);
        const auto parts = all.split('\0');
        const int words = parts.value(1).toInt();
        if (words < 0 || parts.size() < 2 + words) return socket->abort();
        TerminalJob job{.argv = {}, .dir = QFile::decodeName(parts[0]), .environment = {}};
        for (int i = 0; i < words; ++i) job.argv << QFile::decodeName(parts[2 + i]);
        for (qsizetype i = 2 + words; i < parts.size(); ++i)
            if (const auto eq = parts[i].indexOf('='); eq > 0) job.environment.insert(QString::fromLocal8Bit(parts[i].first(eq)), QString::fromLocal8Bit(parts[i].sliced(eq + 1)));
        auto *w = open(job);
        if (!w) return socket->abort();
        auto *s = w->active();
        connect(s, &SkalSession::ended, socket, [socket](int status) {
            socket->write(QByteArray(1, char(status)));
            socket->disconnectFromServer();
        });
        connect(s, &QObject::destroyed, socket, [socket] { socket->disconnectFromServer(); });
    });
}

} // namespace nexit
