#pragma once

#include "account.h"
#include "login_link.h"

#include <QCoreApplication>
#include <QQmlEngine>
#include <QVariantList>

#include <functional>

namespace nexit {

/// The login window: `klara --login`, run as a user without rights before
/// anybody is there. On a new computer it makes the first account.
///
/// After a login who started it starts the desktop, and then ends this.
class Greeter : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString state READ state NOTIFY changed) ///< wait, login, setup or broken.
    Q_PROPERTY(QVariantList accounts READ accounts NOTIFY changed) ///< As Account::toVariant.
    Q_PROPERTY(int last READ last NOTIFY changed) ///< Who was here last.
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    Q_PROPERTY(bool sleeps READ sleeps CONSTANT)

public:
    explicit Greeter(LoginLink *link, QObject *parent = nullptr);
    ~Greeter() override;

    /// The one that `main` made.
    static Greeter *create(QQmlEngine *, QJSEngine *);

    [[nodiscard]] QString state() const { return m_state; }
    [[nodiscard]] QVariantList accounts() const;
    [[nodiscard]] int last() const { return m_last; }
    [[nodiscard]] bool busy() const { return m_busy; }
    [[nodiscard]] bool sleeps() const { return m_sleeps; }

    Q_INVOKABLE void login(int account, const QString &password) { enter(m_accounts.value(account).userName, password).detach(); }
    /// The first person, an administrator, who is logged in then.
    Q_INVOKABLE void setUp(const QString &realName, const QString &userName, const QString &password, const QString &again);
    Q_INVOKABLE [[nodiscard]] QString suggest(const QString &realName) const { return suggestUserName(realName); }
    /// sleep, restart, shutdown
    Q_INVOKABLE void power(const QString &action);

    std::function<void(int status)> end = [](int status) { QCoreApplication::exit(status); };

signals:
    void changed();
    void refused(const QString &why);

private:
    Task<> load();
    Task<> enter(QString userName, QString password);
    Task<> make(Account account, QString password);
    void setBusy(bool on);

    LoginLink *m_link;
    QString m_state = QStringLiteral("wait");
    QList<Account> m_accounts;
    int m_last = 0;
    bool m_busy = false, m_sleeps = qEnvironmentVariableIntValue("NEXIT_CAN_SLEEP") == 1;
};

} // namespace nexit
