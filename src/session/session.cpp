#include "session.h"

#include <QDeadlineTimer>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>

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

QJsonObject readJson(const QString &path)
{
    QFile f(path);
    return f.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(f.readAll()).object() : QJsonObject();
}

void writeJson(const QString &path, const QJsonObject &o)
{
    QDir().mkpath(QFileInfo(path).path());
    QSaveFile f(path);
    if (!f.open(QIODevice::WriteOnly) || f.write(QJsonDocument(o).toJson()) < 0 || !f.commit())
        qWarning("Session: %s: %s", qPrintable(path), qPrintable(f.errorString()));
}

Answer<bool> pause(int ms)
{
    Answer<bool> out;
    QTimer::singleShot(ms, qApp, [out] { out.give(true); });
    return out;
}
} // namespace

Session::Session(ShellController *shell, FilesService *files, const QString &stateDir, QObject *parent)
    : QObject(parent), m_shell(shell), m_files(files), m_dir(stateDir)
{
    s_instance = this;
    m_reopen = readJson(file(u"session.json"_s)).value("reopen"_L1).toBool(true);
    m_second.setInterval(1000);
    connect(&m_second, &QTimer::timeout, this, [this] {
        if (--m_left <= 0) answer(int(m_dialog->buttons.size()) - 1);
        else emit countdownChanged();
    });
}

Session::~Session()
{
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
    writeJson(file(u"session.json"_s), {{u"reopen"_s, on}});
    emit reopenChanged();
}

bool Session::can(const QString &action) const
{
    if (action == "restart"_L1 || action == "shutdown"_L1) return controlsPower;
    return action == "logout"_L1; // nothing here puts a computer to sleep yet
}

void Session::act(const QString &action)
{
    if (!can(action)) return;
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
    m_shell->setModal(this, true);
    emit dialogChanged();
    emit countdownChanged();
    return out;
}

void Session::answer(int button)
{
    if (!m_dialog) return;
    m_second.stop();
    const auto answer = std::exchange(m_dialog, std::nullopt)->answer;
    m_shell->setModal(this, false);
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
    QJsonArray folders;
    for (const auto &w : m_shell->windows())
        if (const auto *f = m_files && w.appId == kFilesAppId ? m_files->windowFor(w.id) : nullptr) folders << f->path();
    return {{u"apps"_s, QJsonArray::fromStringList(openApps())}, {u"folders"_s, folders}};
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
    if (std::exchange(m_leaving, true)) co_return;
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
    // The folders of then, not the one a new desktop shows.
    QList<int> now;
    for (const auto &w : m_shell->windows())
        if (w.appId == kFilesAppId) now << w.id;
    for (const int id : now) m_shell->closeWindow(id);
    for (const auto &f : open["folders"_L1].toArray())
        if (const QString path = f.toString(); m_files && QDir(path).exists()) m_files->openFolder(path);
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
