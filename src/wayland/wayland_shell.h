#pragma once

#include "client.h"
#include "client_style.h"
#include "compositor.h"
#include "core/simulated_shell.h"
#include "decorations.h"
#include "programs.h"

#include <QElapsedTimer>
#include <QProcess>
#include <QWaylandXdgShell>

#include <functional>
#include <map>
#include <memory>

class QQuickWindow;

namespace nexit {

/// Title bar above the contents of a program: 52 px and a line of 1 px.
inline constexpr double kTitleBar = 53;

/// The shell with real programs in its windows. Those that the shell draws
/// itself (the settings) behave as in SimulatedShell.
///
/// The model decides; `sync` tells each program its size and state and which
/// one has the keyboard.
class WaylandShell : public SimulatedShell {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(nexit::Client *desktopClient READ desktopClient NOTIFY desktopChanged) ///< The icons on the wallpaper.
    Q_PROPERTY(bool desktopActive READ desktopActive NOTIFY changed)                   ///< They have the keyboard.
    Q_PROPERTY(bool dragging READ dragging NOTIFY dragChanged)                         ///< A program drags something.
    Q_PROPERTY(QWaylandSurface *dragIcon READ dragIcon NOTIFY dragChanged)
    Q_PROPERTY(QPointF dragPoint MEMBER m_dragPoint NOTIFY dragMoved)

public:
    WaylandShell(std::vector<AppEntry> catalog, QStringList pinned, const QString &styleDir, const QString &plugins);
    ~WaylandShell() override;

    /// Where everything is shown.
    void setWindow(QQuickWindow *window);
    [[nodiscard]] Client *clientOf(int windowId) const;
    [[nodiscard]] QWaylandCompositor *compositor() { return &m_compositor; }
    /// A button went down on this one; menus of others close.
    void pressed(Client *client);

    /// Starts Klara Files, which has the icons on the desktop, and starts it
    /// again if it ends.
    void startFiles();
    [[nodiscard]] Client *desktopClient() const { return m_desktop; }
    [[nodiscard]] bool desktopActive() const { return m_desktopActive; }
    [[nodiscard]] bool dragging() const { return m_dragging; }
    [[nodiscard]] QWaylandSurface *dragIcon() const;
    void focusDesktop() override;
    void focusWindow(int windowId) override;
    void setScreen(QSizeF screen, QRectF workArea) override;
    bool trashFull() const override { return m_trashFull; }
    void openFile(const QString &path, bool reveal) override;
    void chooseFile(const QString &title, const QString &accept, const QStringList &types, std::function<void(const QString &path)> done) override;
    QHash<QString, QString> remembered() const override { return m_remembered; }
    void setRemembered(const QHash<QString, QString> &states) override { m_remembered = states; }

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
    /// What programs made for this desktop take over.
    void setLook(bool dark, bool reduceTransparency) { m_programs->setLook(dark, reduceTransparency); }
    /// How high our title bar above this window is. None in fullscreen, or if
    /// the program draws its own.
    [[nodiscard]] double barOf(const ShellWindow &w) const;

signals:
    void desktopChanged();
    void dragChanged();
    void dragMoved();
    void dropped(); ///< Let go; `dragging` is still true.

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    void addToplevel(QWaylandXdgToplevel *toplevel, QWaylandXdgSurface *surface);
    void addPopup(QWaylandXdgPopup *popup, QWaylandXdgSurface *surface);
    void map(Client *client);
    void setDesktop(Client *client);
    void sizeDesktop();
    [[nodiscard]] bool isDesktop(const Client &client) const;
    void filesEnded();
    void unmap(Client *client);
    void adoptSize(Client *client);
    void spawn(const AppEntry &app);
    /// For programs in our windows.
    [[nodiscard]] QProcessEnvironment environment() const override;
    void sync();
    [[nodiscard]] QString appFor(const Client &client);
    [[nodiscard]] bool hasWindow(const QString &appId) const;
    [[nodiscard]] bool tracked(const QString &appId) const;
    void readMenus();
    bool sendShortcut(const QString &appId, const QString &actionId);

    ClientStyle m_style;
    Compositor m_compositor;
    QWaylandXdgShell m_xdg{&m_compositor};
    std::unique_ptr<XdgDecorations> m_xdgDecorations;
    std::unique_ptr<KdeDecorations> m_kdeDecorations;
    std::unique_ptr<Programs> m_programs;
    QSet<QString> m_own; ///< Apps of the shell; a program cannot pass for them.
    std::vector<std::unique_ptr<Client>> m_clients;
    QHash<QString, QTimer *> m_attention;
    QHash<QProcess *, QString> m_processes;
    QPointer<Client> m_pressed;
    bool m_syncing = false;
    QPointer<Client> m_desktop;
    bool m_desktopActive = false, m_turningToDesktop = false;
    int m_lastFocused = -1;
    bool m_dragging = false;
    QPointF m_dragPoint;
    bool m_trashFull = false;
    QHash<QString, QString> m_remembered;
    std::map<uint, std::function<void(const QString &)>> m_choosing;
    uint m_choices = 0;
    QElapsedTimer m_filesStarted;
    int m_filesFailed = 0;
};

} // namespace nexit
