#pragma once

#include "core/shell_controller.h"
#include "skal_window.h"

#include <QKeyEvent>
#include <QLocalServer>
#include <QQmlEngine>

#include <map>
#include <memory>

namespace nexit {

/// Skal: the windows with `appId == kSkalAppId`, and the socket through which
/// the `skal` command opens windows.
class SkalService : public QObject {
    Q_OBJECT
    QML_NAMED_ELEMENT(Skal)
    QML_SINGLETON
    Q_PROPERTY(nexit::SkalSettings *settings READ settings CONSTANT)

public:
    /// `link` makes the line to a program; empty: a real one.
    explicit SkalService(ShellController *shell, const QString &settingsFile = {}, SkalSession::MakeLink link = {}, QObject *parent = nullptr);
    ~SkalService() override;

    /// The one that `main` made.
    static SkalService *create(QQmlEngine *, QJSEngine *);

    [[nodiscard]] SkalSettings *settings() { return &m_settings; }
    Q_INVOKABLE [[nodiscard]] nexit::SkalWindow *windowFor(int windowId) const;
    /// The view of a closed window is gone.
    Q_INVOKABLE void release(int windowId);

    SkalWindow *open(const QString &dir) { return open(TerminalJob{.argv = {}, .dir = dir, .environment = m_shell->environment()}); }
    SkalWindow *open(TerminalJob job);
    Q_INVOKABLE [[nodiscard]] QVariantList contextMenu(nexit::SkalWindow *window, const QString &link) const;
    Q_INVOKABLE void contextAction(nexit::SkalWindow *window, const QString &id, const QString &link);
    Q_INVOKABLE void openLink(const QString &url);
    std::function<void(const QString &url)> linkOpener;

    /// Waits for the `skal` command. Empty: where it looks by itself.
    bool listen(QString path = {});

private:
    void onShell();
    bool onMenu(const QString &action);
    bool guard(const QList<int> &windowIds);
    [[nodiscard]] std::unique_ptr<SkalSession> session(TerminalJob job);
    [[nodiscard]] std::unique_ptr<SkalSession> sessionIn(const QString &dir);
    [[nodiscard]] SkalWindow *top() const;
    void onCommand(QLocalSocket *socket);

    ShellController *m_shell;
    SkalSettings m_settings;
    SkalSession::MakeLink m_link;
    std::map<int, std::unique_ptr<SkalWindow>> m_windows; ///< Those that are closing too.
    std::optional<TerminalJob> m_opening; ///< For the window that is being made.
    QLocalServer m_server;
};

} // namespace nexit
