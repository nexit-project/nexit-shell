#pragma once

#include "client.h"
#include "client_style.h"
#include "core/simulated_shell.h"
#include "decorations.h"

#include <QElapsedTimer>
#include <QProcess>
#include <QWaylandQuickCompositor>
#include <QWaylandXdgShell>

#include <memory>

class QQuickWindow;

namespace nexit {

/// Title bar above the contents of a program: 52 px and a line of 1 px. None
/// in fullscreen.
inline constexpr double kTitleBar = 53;

/// The shell with real programs in its windows. Those that the shell draws
/// itself (Klara Files) behave as in SimulatedShell.
///
/// The model decides; `sync` tells each program its size and state and which
/// one has the keyboard.
class WaylandShell : public SimulatedShell {
    Q_OBJECT
    QML_ANONYMOUS

public:
    WaylandShell(std::vector<AppEntry> catalog, QStringList pinned, const QString &styleDir, const QString &plugins);
    ~WaylandShell() override;

    /// Where everything is shown.
    void setWindow(QQuickWindow *window);
    [[nodiscard]] Client *clientOf(int windowId) const;
    [[nodiscard]] QWaylandCompositor *compositor() { return &m_compositor; }
    /// A button went down on this one; menus of others close.
    void pressed(Client *client) { m_pressed = client; }

    SizeLimits sizeLimits(int windowId) const override;
    std::optional<int> parentOf(int windowId) const override;
    QSet<QString> attentionApps() const override { return QSet<QString>(m_attention.keyBegin(), m_attention.keyEnd()); }

    void launch(const QString &appId) override;
    void activate(const QString &appId) override;
    void quit(const QString &appId) override;
    void forceQuit(const QString &appId) override;
    void closeWindow(int windowId) override;
    bool run(const QStringList &argv, const QString &dir) override;
    void performMenuAction(const QString &appId, const QString &actionId) override;

    /// The app hops in the Dock for a moment.
    void requestAttention(const QString &appId);

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    void addToplevel(QWaylandXdgToplevel *toplevel, QWaylandXdgSurface *surface);
    void addPopup(QWaylandXdgPopup *popup, QWaylandXdgSurface *surface);
    void map(Client *client);
    void unmap(Client *client);
    void adoptSize(Client *client);
    void spawn(const AppEntry &app);
    /// For programs in our windows.
    [[nodiscard]] QProcessEnvironment environment() const override;
    void sync();
    [[nodiscard]] QString appFor(const Client &client);
    [[nodiscard]] bool hasWindow(const QString &appId) const;
    [[nodiscard]] bool tracked(const QString &appId) const;
    [[nodiscard]] static double barOf(const ShellWindow &w) { return w.fullscreen ? 0 : kTitleBar; }
    bool sendShortcut(const QString &appId, const QString &actionId);

    ClientStyle m_style;
    QWaylandQuickCompositor m_compositor;
    QWaylandXdgShell m_xdg{&m_compositor};
    std::unique_ptr<XdgDecorations> m_xdgDecorations;
    std::unique_ptr<KdeDecorations> m_kdeDecorations;
    QSet<QString> m_own; ///< Apps of the shell; a program cannot pass for them.
    std::vector<std::unique_ptr<Client>> m_clients;
    QHash<QString, QTimer *> m_attention;
    QHash<QProcess *, QString> m_processes;
    QPointer<Client> m_pressed;
    bool m_syncing = false;
};

} // namespace nexit
