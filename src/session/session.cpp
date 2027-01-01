#include "session.h"

#include "core/json_file.h"

#include <QDeadlineTimer>
#include <QJsonArray>

#include <algorithm>
#include <utility>

namespace nexit {

using namespace Qt::StringLiterals;

namespace {
Session *s_instance = nullptr;
constexpr int kSeconds = 60;

QString buttonOf(Session::Leave how)
{
    return how == Session::Leave::Logout ? u"Log Out"_s : how == Session::Leave::Restart ? u"Restart"_s : u"Shut Down"_s;
}
QString verbOf(Session::Leave how) { return buttonOf(how).toLower(); }

Answer<bool> pause(int ms)
{
    Answer<bool> out;
    QTimer::singleShot(ms, qApp, [out] { out.give(true); });
    return out;
}
} // namespace

Session::Session(ShellController *shell, const QString &stateDir, QObject *parent)
    : QObject(parent), m_shell(shell), m_dir(stateDir)
{
    s_instance = this;
    const auto settings = readJson(file(u"session.json"_s));
    m_reopen = settings["reopen"_L1].toBool(true);
    m_lockAfter = std::max(0, settings["lock_after"_L1].toInt(10));
    m_idle.setSingleShot(true);
    connect(&m_idle, &QTimer::timeout, this, &Session::lock);
    qApp->installEventFilter(this);
    m_second.setInterval(1000);
    connect(&m_second, &QTimer::timeout, this, [this] {
        if (--m_left <= 0) answer(int(m_dialog->buttons.size()) - 1);
        else emit countdownChanged();
    });
}

Session::~Session()
{
    m_shell->setModal(this, false);
    if (s_instance == this) s_instance = nullptr;
}

Session *Session::create(QQmlEngine *, QJSEngine *)
{
    QQmlEngine::setObjectOwnership(s_instance, QQmlEngine::CppOwnership);
    return s_instance;
}

QString Session::defaultDir()
{
    const QString state = qEnvironmentVariable("XDG_STATE_HOME");
    return (state.startsWith(u'/') ? state : QDir::homePath() + "/.local/state"_L1) + "/klara"_L1;
}

void Session::setReopen(bool on)
{
    if (std::exchange(m_reopen, on) == on) return;
    saveSettings();
    emit reopenChanged();
}

void Session::setLockAfter(int minutes)
{
    if (std::exchange(m_lockAfter, std::max(0, minutes)) == minutes) return;
    saveSettings();
    watchIdle();
    emit lockAfterChanged();
}

void Session::saveSettings() const
{
    writeJson(file(u"session.json"_s), {{u"reopen"_s, m_reopen}, {u"lock_after"_s, m_lockAfter}});
}

// MARK: the lock screen

void Session::setLink(LoginLink *link)
{
    m_link = link;
    watchIdle();
}

void Session::watchIdle()
{
    if (m_link && canLock && m_lockAfter > 0 && !m_locked) m_idle.start(std::chrono::minutes(m_lockAfter));
    else m_idle.stop();
}

bool Session::eventFilter(QObject *, QEvent *event)
{
    switch (event->type()) {
    case QEvent::KeyPress:
    case QEvent::MouseMove:
    case QEvent::MouseButtonPress:
    case QEvent::MouseButtonRelease:
    case QEvent::Wheel:
    case QEvent::TouchBegin:
    case QEvent::TouchUpdate:
        // Not for each of the many that come in a second.
        if (m_idle.isActive() && m_idle.intervalAsDuration() - m_idle.remainingTimeAsDuration() > std::chrono::seconds(1)) m_idle.start();
        break;
    default: break;
    }
    return false;
}

void Session::lock()
{
    if (m_locked) return;
    if (!m_link || !canLock) {
        // Nobody could check the password: nobody is locked out.
        ask({.title = u"The screen can’t be locked."_s, .message = m_link ? u"Your account has no password."_s : u"The login service is not running."_s, .buttons = {u"OK"_s}});
        return;
    }
    if (m_dialog) answer(0);
    m_locked = true;
    m_idle.stop();
    syncModal();
    emit lockedChanged();
    // It stays locked if the desktop has to be started again.
    m_link->ask({u"locked"_s});
}

void Session::unlock(const QString &password)
{
    if (m_locked && !m_unlocking) check(password).detach();
}

Task<> Session::check(QString password)
{
    const QPointer<Session> there(this);
    m_unlocking = true;
    emit unlockingChanged();
    const auto reply = m_link ? co_await m_link->ask({u"unlock"_s, password}) : LoginLink::Reply{.words = {u"The login service does not answer."_s}};
    if (!there) co_return;
    m_unlocking = false;
    emit unlockingChanged();
    if (!reply.ok) {
        emit refused(reply.error());
        co_return;
    }
    m_locked = false;
    watchIdle();
    emit lockedChanged(); // the desktop is there again, then the keyboard is for it
    syncModal();
}

Task<> Session::sleep()
{
    const QPointer<Session> there(this);
    if (canLock) lock();
    co_await pause(int(drawing.count()));
    if (!there || !m_link) co_return;
    const auto reply = co_await m_link->ask({u"sleep"_s});
    if (!there || reply.ok) co_return;
    if (m_locked) emit refused(reply.error());
    else ask({.title = reply.error(), .buttons = {u"OK"_s}});
}

// MARK: what the menu asks for

bool Session::can(const QString &action) const
{
    if (action == "restart"_L1 || action == "shutdown"_L1) return controlsPower;
    if (action == "sleep"_L1) return m_link && canSleep;
    if (action == "lock"_L1) return m_link && canLock;
    return action == "logout"_L1;
}

void Session::act(const QString &action)
{
    if (!can(action)) return;
    if (action == "lock"_L1) return lock();
    if (action == "sleep"_L1) return sleep().detach();
    leave(action == "logout"_L1 ? Leave::Logout : action == "restart"_L1 ? Leave::Restart : Leave::Shutdown).detach();
}

// MARK: questions

QVariantMap Session::dialog() const
{
    if (!m_dialog) return {};
    return {{u"number"_s, m_dialog->number}, {u"title"_s, m_dialog->title}, {u"message"_s, m_dialog->message},
            {u"buttons"_s, m_dialog->buttons}, {u"leaves"_s, m_dialog->leave.has_value()}};
}

QString Session::countdown() const
{
    if (!m_dialog || !m_dialog->leave) return {};
    const QString what = *m_dialog->leave == Leave::Logout ? u"You will be logged out"_s
        : *m_dialog->leave == Leave::Restart ? u"The computer will restart"_s : u"The computer will shut down"_s;
    return u"%1 automatically in %2 %3."_s.arg(what).arg(m_left).arg(m_left == 1 ? u"second"_s : u"seconds"_s);
}

Answer<int> Session::ask(Dialog d)
{
    if (m_dialog) answer(0);
    d.number = ++m_asked;
    const auto out = d.answer;
    m_dialog = std::move(d);
    if (m_dialog->leave) {
        m_left = kSeconds;
        m_second.start();
    }
    syncModal();
    emit dialogChanged();
    emit countdownChanged();
    return out;
}

void Session::answer(int button)
{
    if (!m_dialog) return;
    m_second.stop();
    const auto answer = std::exchange(m_dialog, std::nullopt)->answer;
    syncModal();
    emit dialogChanged();
    answer.give(button);
}

bool Session::handleKey(const QKeyEvent &e)
{
    if (e.type() == QEvent::KeyPress && !e.isAutoRepeat()) {
        if (e.key() == Qt::Key_Escape) answer(0);
        else if (e.key() == Qt::Key_Return || e.key() == Qt::Key_Enter) answer(int(m_dialog->buttons.size()) - 1);
    }
    return true; // nothing else until it is answered
}

// MARK: leaving

QStringList Session::openApps() const
{
    QStringList out;
    for (const auto &[id, state] : m_shell->runningApps())
        if (const auto *a = m_shell->appById(id); a && !a->persistent) out << id;
    return out;
}

QJsonObject Session::snapshot() const
{
    QJsonObject states;
    for (const auto &[app, state] : m_shell->remembered().asKeyValueRange()) states[app] = state;
    return {{u"apps"_s, QJsonArray::fromStringList(openApps())}, {u"states"_s, states}};
}

Task<bool> Session::closeApps(Leave how)
{
    const auto ids = openApps();
    for (const auto &id : ids) m_shell->quit(id);
    const auto left = [&] {
        QStringList out = openApps();
        out.removeIf([&](const QString &id) { return !ids.contains(id); });
        return out;
    };
    const QDeadlineTimer deadline(patience);
    const QPointer<Session> there(this);
    while (!left().isEmpty() && !deadline.hasExpired()) {
        co_await pause(50);
        if (!there) co_return false;
    }
    // An app with a window asks something; one without has nothing to lose.
    const auto all = left();
    const auto waiting = std::ranges::find_if(all, [&](const QString &id) {
        return std::ranges::any_of(m_shell->windows(), [&](const ShellWindow &w) { return w.appId == id; });
    });
    if (waiting == all.end()) co_return true;
    const auto *app = m_shell->appById(*waiting);
    const int button = co_await ask({.title = u"“%1” is still open."_s.arg(app ? app->name : *waiting),
                                     .message = u"It may be waiting for you to save your work. If you %1 anyway, unsaved changes are lost."_s.arg(verbOf(how)),
                                     .buttons = {u"Cancel"_s, buttonOf(how) + u" Anyway"_s}});
    co_return button == 1;
}

Task<> Session::leave(Leave how)
{
    if (m_locked || std::exchange(m_leaving, true)) co_return;
    const QPointer<Session> there(this);
    const QString what = how == Leave::Logout ? QString() : u" your computer"_s;
    const int button = co_await ask({.title = u"Are you sure you want to %1%2 now?"_s.arg(verbOf(how), what), .buttons = {u"Cancel"_s, buttonOf(how)}, .leave = how});
    if (!there) co_return;
    const auto open = snapshot();
    const bool go = button == 1 && co_await closeApps(how);
    if (!there) co_return;
    m_leaving = false;
    if (!go) co_return;
    const QString list = file(u"open-apps.json"_s);
    if (m_reopen) writeJson(list, open);
    else QFile::remove(list);
    end(how == Leave::Logout ? 0 : how == Leave::Restart ? kRestartStatus : kShutdownStatus);
}

Task<> Session::restore()
{
    const QString list = file(u"open-apps.json"_s);
    const auto open = readJson(list);
    // An app that brings the desktop down is not tried twice.
    if (open.isEmpty() || !QFile::remove(list)) co_return;
    // Programs get theirs when they come.
    QHash<QString, QString> states;
    const auto saved = open["states"_L1].toObject();
    for (auto it = saved.begin(); it != saved.end(); ++it) states[it.key()] = it->toString();
    m_shell->setRemembered(states);
    QStringList wanted;
    for (const auto &a : open["apps"_L1].toArray()) wanted << a.toString();
    const QPointer<Session> there(this);
    const QDeadlineTimer deadline(20'000);
    while (!wanted.isEmpty() && !deadline.hasExpired()) {
        // Some apps appear a little later.
        for (const auto &id : QStringList(wanted))
            if (m_shell->appById(id)) {
                wanted.removeAll(id);
                m_shell->launch(id);
            }
        if (wanted.isEmpty()) break;
        co_await pause(250);
        if (!there) co_return;
    }
}

} // namespace nexit
