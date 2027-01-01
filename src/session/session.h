#pragma once

#include "core/shell_controller.h"
#include "files/files_service.h"
#include "files/task.h"

#include <QJsonObject>
#include <QKeyEvent>
#include <QQmlEngine>
#include <QTimer>
#include <QVariantMap>

#include <chrono>
#include <optional>

namespace nexit {

/// Log out, restart, shut down, and opening again what was open.
///
/// Who started the desktop restarts the computer or turns it off: the exit
/// status says what the person wants (nexit-session of nexit-wayland).
class Session : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    /// {number, title, message, buttons, leaves}; empty: nothing is asked. The
    /// last button is the main one, the first is also Esc.
    Q_PROPERTY(QVariantMap dialog READ dialog NOTIFY dialogChanged)
    Q_PROPERTY(QString countdown READ countdown NOTIFY countdownChanged)
    Q_PROPERTY(bool reopen READ reopen WRITE setReopen NOTIFY reopenChanged) ///< Open again at the next login what is open.

public:
    enum class Leave { Logout, Restart, Shutdown };
    static constexpr int kRestartStatus = 90, kShutdownStatus = 91;

    /// Without `files` no folders are remembered.
    Session(ShellController *shell, FilesService *files, const QString &stateDir = defaultDir(), QObject *parent = nullptr);
    ~Session() override;

    static Session *create(QQmlEngine *, QJSEngine *);
    static QString defaultDir();

    [[nodiscard]] QVariantMap dialog() const;
    [[nodiscard]] QString countdown() const;
    [[nodiscard]] bool reopen() const { return m_reopen; }
    void setReopen(bool on);

    /// logout, restart, shutdown, sleep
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
    bool controlsPower = qEnvironmentVariableIntValue("NEXIT_SESSION_LEAVES") == 1;

signals:
    void dialogChanged();
    void countdownChanged();
    void reopenChanged();

private:
    struct Dialog {
        QString title, message;
        QStringList buttons;
        std::optional<Leave> leave; ///< Counts down.
        int number = 0;
        Answer<int> answer{};
    };

    Answer<int> ask(Dialog d);
    [[nodiscard]] QStringList openApps() const;
    [[nodiscard]] QJsonObject snapshot() const;
    Task<bool> closeApps(Leave how);
    [[nodiscard]] QString file(const QString &name) const { return m_dir + u'/' + name; }

    ShellController *m_shell;
    FilesService *m_files;
    QString m_dir;
    std::optional<Dialog> m_dialog;
    int m_asked = 0, m_left = 0;
    QTimer m_second;
    bool m_reopen = true, m_leaving = false;
};

} // namespace nexit
