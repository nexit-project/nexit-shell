#pragma once

#include "account.h"
#include "core/shell_controller.h"
#include "core/task.h"
#include "login_link.h"

#include <QCoreApplication>
#include <QJsonObject>
#include <QKeyEvent>
#include <QPointer>
#include <QQmlEngine>
#include <QTimer>
#include <QVariantMap>

#include <chrono>
#include <optional>

namespace nexit {

/// The lock screen, sleep, log out, restart, shut down, and opening again what
/// was open.
///
/// Who started the desktop restarts the computer or turns it off: the exit
/// status says what the person wants. The same one checks passwords and
/// puts the computer to sleep, through `LoginLink`.
class Session : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    /// {number, title, message, buttons, leaves}; empty: nothing is asked. The
    /// last button is the main one, the first is also Esc.
    Q_PROPERTY(QVariantMap dialog READ dialog NOTIFY dialogChanged)
    Q_PROPERTY(QString countdown READ countdown NOTIFY countdownChanged)
    Q_PROPERTY(bool reopen READ reopen WRITE setReopen NOTIFY reopenChanged) ///< Open again at the next login what is open.
    Q_PROPERTY(bool locked READ locked NOTIFY lockedChanged)
    Q_PROPERTY(bool unlocking READ unlocking NOTIFY unlockingChanged) ///< A password is being checked.
    Q_PROPERTY(QVariantMap account READ account CONSTANT) ///< Whose desktop it is, as Account::toVariant.
    /// Minutes without mouse and keyboard until the screen locks; 0: never.
    Q_PROPERTY(int lockAfter READ lockAfter WRITE setLockAfter NOTIFY lockAfterChanged)

public:
    enum class Leave { Logout, Restart, Shutdown };

    explicit Session(ShellController *shell, const QString &stateDir = defaultDir(), QObject *parent = nullptr);
    ~Session() override;

    static Session *create(QQmlEngine *, QJSEngine *);
    static QString defaultDir();

    [[nodiscard]] QVariantMap dialog() const;
    [[nodiscard]] QString countdown() const;
    [[nodiscard]] bool reopen() const { return m_reopen; }
    void setReopen(bool on);

    /// Without one the screen cannot be locked.
    void setLink(LoginLink *link);
    [[nodiscard]] bool locked() const { return m_locked; }
    [[nodiscard]] bool unlocking() const { return m_unlocking; }
    [[nodiscard]] QVariantMap account() const { return m_account.toVariant(); }
    [[nodiscard]] int lockAfter() const { return m_lockAfter; }
    void setLockAfter(int minutes);
    /// Nothing but the password brings the desktop back.
    void lock();
    Q_INVOKABLE void unlock(const QString &password);

    /// logout, restart, shutdown, sleep, lock
    [[nodiscard]] bool can(const QString &action) const;
    void act(const QString &action);

    [[nodiscard]] bool asking() const { return m_dialog.has_value(); }
    Q_INVOKABLE void answer(int button);
    bool handleKey(const QKeyEvent &event);

    /// Asks, closes every app (they may still ask to save), then ends. An app
    /// that stays open stops it.
    Task<> leave(Leave how);
    /// Opens what was open at the last log out, once.
    Task<> restore();

    /// Ends the desktop with this status.
    std::function<void(int status)> end = [](int status) { QCoreApplication::exit(status); };
    /// How long apps may take to close before we say who is in the way.
    std::chrono::milliseconds patience{12'000};
    /// For the lock screen to be drawn before the computer sleeps.
    std::chrono::milliseconds drawing{600};
    /// Somebody without a password could not come back.
    bool canLock = qEnvironmentVariable("NEXIT_CAN_LOCK") != QLatin1String("0");
    bool canSleep = qEnvironmentVariableIntValue("NEXIT_CAN_SLEEP") == 1;
    bool controlsPower = qEnvironmentVariableIntValue("NEXIT_SESSION_LEAVES") == 1;

signals:
    void dialogChanged();
    void countdownChanged();
    void reopenChanged();
    void lockedChanged();
    void unlockingChanged();
    void lockAfterChanged();
    void refused(const QString &why); ///< For the lock screen.

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    struct Dialog {
        QString title, message;
        QStringList buttons;
        std::optional<Leave> leave; ///< Counts down.
        int number = 0;
        Answer<int> answer{};
    };

    Answer<int> ask(Dialog d);
    /// The screen of the shell alone has the keyboard.
    void syncModal() { m_shell->setModal(this, m_locked || m_dialog); }
    void saveSettings() const;
    void watchIdle();
    Task<> check(QString password);
    Task<> sleep();
    [[nodiscard]] QStringList openApps() const;
    [[nodiscard]] QJsonObject snapshot() const;
    Task<bool> closeApps(Leave how);
    [[nodiscard]] QString file(const QString &name) const { return m_dir + u'/' + name; }

    ShellController *m_shell;
    QString m_dir;
    std::optional<Dialog> m_dialog;
    int m_asked = 0, m_left = 0;
    QTimer m_second;
    QPointer<LoginLink> m_link;
    Account m_account = Account::current();
    QTimer m_idle;
    int m_lockAfter = 10;
    bool m_reopen = true, m_leaving = false, m_locked = false, m_unlocking = false;
};

} // namespace nexit
