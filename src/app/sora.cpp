#include "sora.h"

#include "core/json_file.h"
#include "core/layout.h"

#include <QDateTime>
#include <QGuiApplication>
#include <QLocale>
#include <QScreen>

#include <cmath>
#include <utility>

namespace nexit {

using namespace Qt::StringLiterals;

namespace {
Sora *s_instance = nullptr;

/// A text field of ours has the keyboard.
bool typing()
{
    const auto *focus = QGuiApplication::focusObject();
    return focus && (focus->inherits("QQuickTextInput") || focus->inherits("QQuickTextEdit"));
}
}

Sora::Sora(ShellController *shell, const QStringList &wallpapers, QObject *parent)
    : QObject(parent), m_shell(shell), m_switcher(shell), m_wallpapers(wallpapers, configDir() + u"/klara/appearance.json"_s)
{
    connect(&m_wallpapers, &Wallpapers::changed, this, &Sora::wallpaperChanged);
    s_instance = this;
    connect(shell, &ShellController::changed, this, [this] {
        ++m_revision;
        emit revisionChanged();
        // Whoever turns to a window wants to see it.
        if (m_desktopShown && (m_shell->spreadActive() || m_before != std::pair(m_shell->focusedWindowId(), m_shell->windows().size()))) showDesktop(false);
    });
    connect(shell, &ShellController::settingsWanted, this, [this](const QString &part) {
        if (part == "wallpaper"_L1) openPanel(part);
        else m_shell->activate(kSettingsAppId);
    });
    shell->onAppAction = [this](const QString &app, const QString &action) { return onAppAction(app, action); };
    m_minute.setSingleShot(true);
    const auto tick = [this] {
        emit clockChanged();
        const auto now = QTime::currentTime();
        m_minute.start(60'050 - now.second() * 1000 - now.msec());
    };
    connect(&m_minute, &QTimer::timeout, this, tick);
    tick();
    qGuiApp->installEventFilter(this);
}

Sora::~Sora()
{
    m_shell->onAppAction = {};
    m_shell->unregisterMenuState({});
    s_instance = nullptr;
}

Sora *Sora::create(QQmlEngine *, QJSEngine *)
{
    QQmlEngine::setObjectOwnership(s_instance, QQmlEngine::CppOwnership);
    return s_instance;
}

void Sora::setDark(bool v)
{
    if (std::exchange(m_dark, v) != v) emit lookChanged();
}

void Sora::setReduceTransparency(bool v)
{
    if (std::exchange(m_reduceTransparency, v) != v) emit lookChanged();
}

void Sora::showDesktop(bool on)
{
    if (on == m_desktopShown) return;
    if (on) m_shell->dismissSpread();
    m_before = {m_shell->focusedWindowId(), m_shell->windows().size()};
    m_desktopShown = on;
    emit desktopShownChanged();
}

bool Sora::slow() const
{
    return QGuiApplication::queryKeyboardModifiers() & Qt::ShiftModifier;
}

double Sora::pointsPerPixel() const
{
    return 72.0 / QGuiApplication::primaryScreen()->logicalDotsPerInchY();
}

QString Sora::clockText() const
{
    const QLocale locale = QLocale() == QLocale::c() ? QLocale(QLocale::English, QLocale::UnitedStates) : QLocale();
    const auto now = QDateTime::currentDateTime();
    const bool ampm = locale.timeFormat(QLocale::ShortFormat).contains(u'a', Qt::CaseInsensitive);
    return locale.toString(now, u"ddd MMM d"_s) + u"  "_s + locale.toString(now.time(), ampm ? u"h:mm AP"_s : u"HH:mm"_s);
}

QString Sora::version() const
{
    return QStringLiteral(KLARA_VERSION);
}

void Sora::openPanel(const QString &kind, const QString &appId)
{
    m_panel = kind;
    m_panelAppId = appId;
    m_shell->setModal(this, !kind.isEmpty());
    emit panelChanged();
}

void Sora::menuAction(int menu, const QString &id)
{
    if (menu == 0) onSystemAction(id);
    else m_shell->performMenuAction(m_shell->focusedAppId(), id);
}

void Sora::onSystemAction(const QString &id)
{
    if (id == "about_klara"_L1) openPanel(u"about"_s);
    else if (id == "force_quit"_L1) openPanel(u"force_quit"_s);
    else if (id == "klara_settings"_L1) m_shell->activate(kSettingsAppId);
    else if (id == "search"_L1 && m_search) m_search->show();
    else if (id == "clipboard"_L1 && m_history) m_history->show();
    else if (m_session) m_session->act(id);
}

bool Sora::onAppAction(const QString &appId, const QString &action)
{
    if (!m_shell->appById(appId)) return false;
    if (action == "about"_L1 || action == "help"_L1) openPanel(action, appId);
    else return false;
    return true;
}

QVariantList Sora::helpLines() const
{
    QVariantList out;
    const auto add = [&](const QString &label, const QString &keys = {}) { out << QVariantMap{{u"label"_s, label}, {u"keys"_s, keys}}; };
    add(u"Everywhere"_s);
    add(u"Apps"_s, u"F4"_s);
    add(u"Search apps, settings and files"_s, u"Super+S"_s);
    add(u"Clipboard history"_s, u"Shift+Super+V"_s);
    add(u"Overview of all windows"_s, u"F3"_s);
    add(u"Show the desktop"_s, u"Super+F3"_s);
    add(u"Windows of this app"_s, u"Ctrl+Down"_s);
    add(u"Switch windows"_s, u"Alt+Tab"_s);
    add(u"Window to a side or corner"_s, u"Super+Arrows"_s);
    add(u"Previous or next workspace"_s, u"Ctrl+Left, Ctrl+Right"_s);
    add(u"Dark mode"_s, u"Ctrl+Super+D"_s);
    add(u"Force Quit"_s, u"Alt+Super+Esc"_s);
    add(u"Lock Screen"_s, u"Ctrl+Super+Q"_s);
    add(u"Log Out"_s, u"Shift+Super+Q"_s);
    // The menus of other programs are inside their windows.
    if (const auto *app = m_shell->appById(m_panelAppId); app && !app->about.isEmpty()) {
        add(app->name);
        for (const auto &menu : app->menus())
            for (const auto &entry : menu.items)
                if (const auto *a = std::get_if<MenuAction>(&entry); a && a->enabled && !a->shortcut.isEmpty()) add(a->label, a->shortcut);
    }
    return out;
}

QVariantMap Sora::windowInfo(int id) const
{
    const auto *w = m_shell->windowById(id);
    if (!w) return {};
    return {{u"rect"_s, w->rect}, {u"title"_s, w->title}, {u"workspace"_s, w->workspace}};
}

QObject *Sora::surfaceOf(int windowId) const
{
    return surfaces ? surfaces(windowId) : nullptr;
}

void Sora::setSession(Session *session)
{
    m_session = session;
    connect(session, &Session::lockedChanged, this, [this] {
        if (!m_session->locked()) return;
        closePanel();
        if (m_search) m_search->close();
        if (m_history) m_history->close();
    });
    m_shell->registerMenuState({}, [session](const QString &id) -> std::optional<MenuItemState> {
        static const QSet<QString> leaving{u"sleep"_s, u"restart"_s, u"shutdown"_s, u"lock"_s, u"logout"_s};
        if (leaving.contains(id)) return MenuItemState{.enabled = session->can(id)};
        return std::nullopt;
    });
}

void Sora::setSearch(Search *search)
{
    m_search = search;
    search->settings = {
        {u"wallpaper"_s, u"Wallpaper"_s, u"user-desktop"_s, u"desktop background picture image"_s},
        {u"dark"_s, u"Dark Mode"_s, u"org.gnome.Settings"_s, u"appearance theme light"_s},
        {u"transparency"_s, u"Reduce Transparency"_s, u"org.gnome.Settings"_s, u"appearance glass"_s},
    };
    search->onSetting = [this](const QString &id) {
        if (id == "wallpaper"_L1) openPanel(id);
        else if (id == "dark"_L1) setDark(!m_dark);
        else if (id == "transparency"_L1) setReduceTransparency(!m_reduceTransparency);
    };
    search->onFile = [this](const QString &path, bool reveal) { m_shell->openFile(path, reveal); };
}

QString Sora::picture() const
{
    QString file = qEnvironmentVariable("KLARA_WALLPAPER");
    if (const auto *c = m_wallpapers.current(); file.isEmpty() && c) file = c->file;
    return QString::fromLatin1(file.toUtf8().toBase64(QByteArray::Base64UrlEncoding));
}

QVariantList Sora::wallpapers() const
{
    QVariantList out;
    for (const auto &c : m_wallpapers.choices())
        out << QVariantMap{{u"id"_s, c.id}, {u"name"_s, c.name}, {u"picture"_s, QUrl::fromLocalFile(c.file)}, {u"chosen"_s, &c == m_wallpapers.current()}};
    return out;
}

void Sora::browseWallpaper()
{
    closePanel();
    m_shell->chooseFile(u"Choose a Wallpaper"_s, u"Choose"_s, {u"image/*"_s}, [there = QPointer(this)](const QString &path) {
        if (there && !path.isEmpty()) there->chooseWallpaper(path);
    });
}

QUrl Sora::wallpaper(const QString &picture, const QString &kind, double width, double height, double ratio) const
{
    if (width < 1 || height < 1) return {};
    return QUrl(u"image://wallpaper/%1/%2x%3/%4/%5"_s.arg(kind).arg(std::lround(width * ratio)).arg(std::lround(height * ratio)).arg(ratio).arg(picture));
}

double Sora::easeOutCubic(double t) const
{
    return kEaseOutCubic.at(t);
}

// MARK: keys

bool Sora::eventFilter(QObject *watched, QEvent *event)
{
    // A key comes to the window first, then to the item in it.
    if (watched->isWindowType() && (event->type() == QEvent::KeyPress || event->type() == QEvent::KeyRelease))
        return handleKey(*static_cast<QKeyEvent *>(event));
    return false;
}

QString Sora::appShortcut(int key, Qt::KeyboardModifiers mods) const
{
    const bool shift = mods & Qt::ShiftModifier, super = mods & Qt::MetaModifier, ctrl = mods & Qt::ControlModifier, alt = mods & Qt::AltModifier;
    if (shift) return {};
    const bool inSettings = m_shell->focusedAppId() == kSettingsAppId;
    const auto &app = m_shell->focusedApp();
    if (!super) {
        if (!ctrl || alt) return {};
        if (key == Qt::Key_Comma && app.hasSettings) return u"settings"_s;
        if (key == Qt::Key_W && inSettings) return u"close_window"_s;
        return {};
    }
    if (key == Qt::Key_H && !ctrl) return alt ? u"hide_others"_s : u"hide"_s;
    if (alt) return {};
    if (ctrl) return key == Qt::Key_F ? u"enter_fullscreen"_s : key == Qt::Key_S ? u"toggle_sidebar"_s : QString();
    switch (key) {
    case Qt::Key_M: return u"minimize"_s;
    case Qt::Key_Q: return app.persistent ? QString() : u"quit"_s;
    case Qt::Key_Comma: return app.hasSettings ? u"settings"_s : QString();
    case Qt::Key_W: return inSettings ? u"close_window"_s : QString();
    default: return {};
    }
}

bool Sora::handleKey(const QKeyEvent &event)
{
    const auto mods = event.modifiers();
    const int key = event.key();
    const bool press = event.type() == QEvent::KeyPress, down = press && !event.isAutoRepeat();
    const bool shift = mods & Qt::ShiftModifier, super = mods & Qt::MetaModifier, alt = mods & Qt::AltModifier;
    const bool anyCtrl = mods & Qt::ControlModifier, ctrl = anyCtrl && !alt;

    if (m_loginWindow) return false;
    if (m_switcher.isOpen()) {
        if (!press && event.isAutoRepeat()) return true;
        // Platforms differ in whether the key let go still counts as held.
        const bool altUp = !press && key == Qt::Key_Alt, superUp = !press && (key == Qt::Key_Meta || key == Qt::Key_Super_L || key == Qt::Key_Super_R);
        return m_switcher.handleKey(key, press, alt && !altUp, super && !superUp, shift);
    }
    if (m_session && m_session->locked()) return false; // all for the password
    if (m_session && m_session->asking()) return m_session->handleKey(event);
    if (!press) return false;
    if (super && key == Qt::Key_Q && (ctrl || shift)) {
        if (down) onSystemAction(ctrl ? u"lock"_s : u"logout"_s);
        return true;
    }
    if (super && alt && key == Qt::Key_Escape) {
        if (down) onSystemAction(u"force_quit"_s);
        return true;
    }
    if (!m_panel.isEmpty()) return false;
    // The same keys close them.
    const bool finds = super && !anyCtrl && !alt && !shift && key == Qt::Key_S, recalls = super && shift && !anyCtrl && !alt && key == Qt::Key_V;
    if (finds && m_search) {
        if (down && m_search->isOpen()) m_search->close();
        else if (down && !m_menuOpen) {
            if (m_history) m_history->close();
            m_search->show();
        }
        return true;
    }
    if (recalls && m_history) {
        if (down && m_history->isOpen()) m_history->close();
        else if (down && !m_menuOpen) {
            if (m_search) m_search->close();
            m_history->show();
        }
        return true;
    }
    if ((m_search && m_search->isOpen()) || (m_history && m_history->isOpen())) return false;
    if (key == Qt::Key_F4 && !alt) {
        if (down) m_shell->setAppGrid(!m_shell->appGridOpen());
        return true;
    }
    if (m_switcher.opens(key, alt, super, anyCtrl, shift, event.isAutoRepeat())) return true;
    if (super && !anyCtrl && !alt && !shift) {
        std::optional<Direction> to;
        switch (key) {
        case Qt::Key_Left: to = Direction::Left; break;
        case Qt::Key_Right: to = Direction::Right; break;
        case Qt::Key_Up: to = Direction::Up; break;
        case Qt::Key_Down: to = Direction::Down; break;
        default: break;
        }
        if (to) {
            if (const auto *w = m_shell->focusedWindow(); down && w && !m_shell->spreadActive() && !m_shell->appGridOpen()) m_shell->snapTowards(w->id, *to);
            return true;
        }
    }
    if ((m_menuOpen || typing()) && key != Qt::Key_F3) return false;
    if (ctrl && super && !shift) {
        if (key == Qt::Key_T) {
            if (down) setReduceTransparency(!m_reduceTransparency);
            return true;
        }
        if (key == Qt::Key_D) {
            if (down) setDark(!m_dark);
            return true;
        }
    }
    if (ctrl && !shift) {
        switch (key) {
        case Qt::Key_Left:
        case Qt::Key_Right: {
            const int target = m_shell->currentWorkspace() + (key == Qt::Key_Left ? -1 : 1);
            if (target >= 0 && target < m_shell->workspaceCount()) m_shell->switchWorkspace(target);
            return true;
        }
        case Qt::Key_Up:
            if (down) m_shell->toggleSpread();
            return true;
        case Qt::Key_Down:
            if (down) m_shell->toggleSpread(m_shell->focusedAppId());
            return true;
        default: break;
        }
    }
    if (key == Qt::Key_F3) {
        if (!down) return true;
        if (super) showDesktop(!m_desktopShown);
        else m_shell->toggleSpread();
        return true;
    }
    if (m_shell->appGridOpen()) return false; // its search field has them
    if (const QString action = appShortcut(key, mods); !action.isEmpty()) {
        if (down) m_shell->performMenuAction(m_shell->focusedAppId(), action);
        return true;
    }
    if (key == Qt::Key_Escape && m_shell->spreadActive()) {
        m_shell->dismissSpread();
        return true;
    }
    return false;
}

} // namespace nexit
