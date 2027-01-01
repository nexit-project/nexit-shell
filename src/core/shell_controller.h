#pragma once

#include "app_entry.h"
#include "types.h"

#include <QHash>
#include <QObject>
#include <QProcessEnvironment>
#include <QSet>
#include <QVariant>
#include <QtQmlIntegration/qqmlintegration.h>

#include <functional>
#include <set>
#include <vector>

namespace nexit {

/// The contract between the shell UI (Dock, Pane, windows) and whatever runs
/// the apps: `SimulatedShell` today, a Wayland compositor later.
class ShellController : public QObject {
    Q_OBJECT
    QML_ANONYMOUS

    Q_PROPERTY(QString focusedAppId READ focusedAppId NOTIFY changed)
    Q_PROPERTY(int focusedWindowId READ focusedWindowId NOTIFY changed)
    Q_PROPERTY(int fullscreenWindowId READ fullscreenWindowId NOTIFY changed)
    Q_PROPERTY(int workspaceCount READ workspaceCount NOTIFY changed)
    Q_PROPERTY(int currentWorkspace READ currentWorkspace NOTIFY changed)
    Q_PROPERTY(bool spreadActive READ spreadActive NOTIFY changed)
    Q_PROPERTY(QString spreadAppId READ spreadAppId NOTIFY changed)
    Q_PROPERTY(bool appGridOpen READ appGridOpen WRITE setAppGrid NOTIFY changed)
    Q_PROPERTY(bool menuOpen READ menuOpen WRITE setMenuOpen NOTIFY changed)
    Q_PROPERTY(bool takesKeyboard READ shellTakesKeyboard NOTIFY changed)
    Q_PROPERTY(bool trashFull READ trashFull NOTIFY changed)
    Q_PROPERTY(QRectF primaryScreen READ primaryScreen NOTIFY changed)
    Q_PROPERTY(QVariant snapPreview READ snapPreviewVariant NOTIFY changed)
    Q_PROPERTY(QVariantList menus READ menus NOTIFY changed)

public:
    using MenuHandler = std::function<bool(const QString &actionId)>;
    /// Return true to keep the windows for now (the app asks the user).
    using CloseGuard = std::function<bool(const QList<int> &windowIds)>;
    /// nullopt: nothing special about this item.
    using MenuState = std::function<std::optional<MenuItemState>(const QString &actionId)>;
    using AppAction = std::function<bool(const QString &appId, const QString &actionId)>;

    using QObject::QObject;

    [[nodiscard]] virtual const std::vector<AppEntry> &catalog() const = 0;
    [[nodiscard]] virtual QStringList pinnedAppIds() const = 0;
    /// Running apps in launch order.
    [[nodiscard]] virtual std::vector<std::pair<QString, AppRunState>> runningApps() const = 0;
    /// Apps that ask for attention; their Dock icon bounces.
    [[nodiscard]] virtual QSet<QString> attentionApps() const { return {}; }
    /// Windows of all Workspaces in stacking order: first is bottom.
    [[nodiscard]] virtual const std::vector<ShellWindow> &windows() const = 0;
    /// The app whose menus the Pane shows; falls back to the file manager.
    [[nodiscard]] virtual QString focusedAppId() const = 0;

    // Workspaces
    [[nodiscard]] virtual int workspaceCount() const = 0;
    [[nodiscard]] virtual int currentWorkspace() const = 0;
    Q_INVOKABLE virtual void switchWorkspace(int index) = 0;
    Q_INVOKABLE virtual void addWorkspace() = 0;
    /// Its windows move to the neighbouring one.
    Q_INVOKABLE virtual void removeWorkspace(int index) = 0;
    Q_INVOKABLE virtual void moveWindowToWorkspace(int windowId, int workspace) = 0;

    // Spread / Overview
    [[nodiscard]] virtual bool spreadActive() const = 0;
    /// Empty while active means Overview (all windows + Workspaces bar).
    [[nodiscard]] virtual QString spreadAppId() const = 0;
    Q_INVOKABLE virtual void requestSpread(const QString &appId = {}) = 0;
    Q_INVOKABLE virtual void dismissSpread() = 0;
    Q_INVOKABLE void toggleSpread(const QString &appId = {});

    // App grid and modal shell UI
    [[nodiscard]] bool appGridOpen() const { return m_appGrid; }
    Q_INVOKABLE void setAppGrid(bool open);
    void setModal(const QObject *owner, bool modal);
    [[nodiscard]] bool menuOpen() const { return m_menuOpen; }
    void setMenuOpen(bool open);
    /// The shell's own UI needs the keyboard, whatever window is on top.
    [[nodiscard]] bool shellTakesKeyboard() const { return spreadActive() || m_appGrid || !m_modal.empty(); }

    // Apps and windows
    [[nodiscard]] const AppEntry *appById(const QString &id) const;
    [[nodiscard]] const AppEntry &focusedApp() const;
    [[nodiscard]] const ShellWindow *windowById(int id) const;
    [[nodiscard]] const ShellWindow *topWindowOf(const QString &appId) const;
    /// The window the keyboard belongs to.
    [[nodiscard]] virtual const ShellWindow *focusedWindow() const { return topWindowOf(focusedAppId()); }
    [[nodiscard]] virtual SizeLimits sizeLimits(int) const { return {}; }
    /// The window a dialog belongs to; the dialog stays above it.
    [[nodiscard]] virtual std::optional<int> parentOf(int) const { return std::nullopt; }

    Q_INVOKABLE virtual void launch(const QString &appId) = 0;
    Q_INVOKABLE virtual void activate(const QString &appId) = 0;
    Q_INVOKABLE virtual void quit(const QString &appId) = 0;
    /// Hide put windows away that Show All brings back.
    [[nodiscard]] virtual bool anyHidden() const { return false; }
    /// Ends the app without asking; what it has not saved is lost.
    Q_INVOKABLE virtual void forceQuit(const QString &appId) = 0;
    /// Starts any program in a folder; false if that is not possible.
    virtual bool run(const QStringList &argv, const QString &dir);
    /// What programs that are started here get.
    [[nodiscard]] virtual QProcessEnvironment environment() const { return QProcessEnvironment::systemEnvironment(); }
    virtual int openWindow(const QString &appId, const QString &title = {}, std::optional<QRectF> rect = std::nullopt) = 0;
    virtual void setWindowTitle(int windowId, const QString &title) = 0;
    /// Clicking the empty desktop: the file manager gets the focus without
    /// raising any window.
    Q_INVOKABLE virtual void focusDesktop() = 0;
    Q_INVOKABLE virtual void focusWindow(int windowId) = 0;
    Q_INVOKABLE virtual void minimizeWindow(int windowId) = 0;
    Q_INVOKABLE virtual void restoreWindow(int windowId) = 0;
    Q_INVOKABLE virtual void closeWindow(int windowId) = 0;
    /// With `at`, the pointer that drags it, a zoomed or snapped window gets
    /// its former size back and stays under the pointer.
    virtual void moveWindow(int windowId, QPointF delta, std::optional<QPointF> at = std::nullopt) = 0;
    /// No zone brings back the previous rect.
    virtual void snapWindow(int windowId, std::optional<SnapZone> zone, std::optional<QRectF> on = std::nullopt) = 0;
    virtual void resizeWindow(int windowId, const QRectF &rect) = 0;
    /// An edge or corner (`sx`, `sy`) has been dragged by `by` since `start`.
    Q_INVOKABLE void resizeFrom(int windowId, const QRectF &start, int sx, int sy, QPointF by);
    Q_INVOKABLE virtual void toggleZoom(int windowId) = 0;
    Q_INVOKABLE virtual void toggleFullscreen(int windowId) = 0;
    virtual void setPinned(const QString &appId, bool pinned) = 0;
    virtual void movePinned(const QString &appId, int toIndex) = 0;
    Q_INVOKABLE virtual void performMenuAction(const QString &appId, const QString &actionId) = 0;
    Q_INVOKABLE void togglePinned(const QString &appId) { setPinned(appId, !isPinned(appId)); }
    Q_INVOKABLE void unpin(const QString &appId) { setPinned(appId, false); }
    Q_INVOKABLE void movePinnedTo(const QString &appId, int toIndex) { movePinned(appId, toIndex); }
    Q_INVOKABLE [[nodiscard]] bool isPinned(const QString &appId) const { return pinnedAppIds().contains(appId); }

    // Dragging
    [[nodiscard]] std::optional<SnapPreview> snapPreview() const;
    Q_INVOKABLE void dragWindow(int windowId, QPointF delta, QPointF pointer);
    /// The dragged window is let go: at an edge of the screen it snaps.
    Q_INVOKABLE void endDrag(int windowId, bool cancelled = false);
    /// Super and an arrow: to the side, into a corner, all of the screen, and
    /// back. The same side twice brings back the previous rect.
    void snapTowards(int windowId, Direction to);

    // Klara Files, which is a program of its own
    [[nodiscard]] virtual bool trashFull() const { return false; }
    /// Opens a file or folder, or only shows it where it is.
    virtual void openFile(const QString &, bool /*reveal*/) {}
    /// Asks the person for one; `done` gets its path, or an empty one.
    virtual void chooseFile(const QString & /*title*/, const QString & /*accept*/, const QStringList & /*types*/, std::function<void(const QString &path)>) {}
    /// What programs need to have their windows back, by app.
    [[nodiscard]] virtual QHash<QString, QString> remembered() const { return {}; }
    virtual void setRemembered(const QHash<QString, QString> &) {}

    // Screens
    Q_INVOKABLE virtual void setScreen(QSizeF screen, QRectF workArea) = 0;
    [[nodiscard]] virtual QSizeF screenSize() const = 0;
    [[nodiscard]] virtual QRectF workArea() const = 0;
    [[nodiscard]] virtual std::vector<ShellScreen> screens() const;
    [[nodiscard]] QRectF primaryScreen() const;
    /// The screen most of `r` is on, else the nearest.
    [[nodiscard]] ShellScreen screenOf(const QRectF &r) const;
    [[nodiscard]] QRectF workAreaOf(const QRectF &r) const;
    /// How far up the title bar of a window at `r` may go.
    [[nodiscard]] double topLimit(const QRectF &r) const;
    [[nodiscard]] const ShellWindow *fullscreenWindow() const;

    // In-process apps
    void registerMenuHandler(const QString &appId, MenuHandler h) { m_handlers[appId] = std::move(h); }
    void unregisterMenuHandler(const QString &appId) { m_handlers.remove(appId); }
    /// Says which items can be chosen now; an empty id is the system menu.
    void registerMenuState(const QString &appId, MenuState s) { m_states[appId] = std::move(s); }
    void unregisterMenuState(const QString &appId) { m_states.remove(appId); }
    void registerCloseGuard(const QString &appId, CloseGuard g) { m_guards[appId] = std::move(g); }
    void unregisterCloseGuard(const QString &appId) { m_guards.remove(appId); }
    /// Menu actions the UI answers for every app: About, Settings, Help.
    AppAction onAppAction;

    /// Clicking an app icon in the Dock: not running → launch; in the
    /// background → activate; focused → restore a window, else its Spread.
    Q_INVOKABLE void dockActivate(const QString &appId);

    // For QML
    [[nodiscard]] int focusedWindowId() const;
    [[nodiscard]] int fullscreenWindowId() const;
    [[nodiscard]] QVariant snapPreviewVariant() const;
    /// The system menu and those of the focused app.
    [[nodiscard]] QVariantList menus() const;
    /// The items of one of them, as they are right now.
    Q_INVOKABLE [[nodiscard]] QVariantList menuItems(int index) const;
    Q_INVOKABLE [[nodiscard]] QVariantMap app(const QString &appId) const;
    Q_INVOKABLE [[nodiscard]] QVariantList appMenus(const QString &appId) const;
    /// Running apps that can be ended.
    Q_INVOKABLE [[nodiscard]] QVariantList quittableApps() const;
    Q_INVOKABLE [[nodiscard]] QVariantList windowsOf(int workspace) const;
    /// Apps of the grid, by name; those that match `query` best first.
    Q_INVOKABLE [[nodiscard]] QVariantList searchApps(const QString &query) const;

signals:
    void changed();
    /// A program wants the person to see these, like "wallpaper".
    void settingsWanted(const QString &part);

protected:
    bool closeHeldBack(const QString &appId, const QList<int> &windowIds) const;
    bool dispatchToInProcessApp(const QString &appId, const QString &actionId) const;

private:
    [[nodiscard]] std::vector<MenuBarMenu> currentMenus() const;
    /// With the state of every item, and the open windows.
    [[nodiscard]] std::vector<MenuBarMenu> menusOf(const AppEntry &app) const;
    [[nodiscard]] MenuItemState stateOf(const AppEntry &app, const MenuAction &item) const;
    [[nodiscard]] std::optional<SnapPreview> snapAt(int windowId, QPointF p) const;

    bool m_appGrid = false;
    bool m_menuOpen = false;
    std::set<const QObject *> m_modal;
    std::optional<SnapPreview> m_snapPreview;
    QHash<QString, MenuHandler> m_handlers;
    QHash<QString, MenuState> m_states;
    QHash<QString, CloseGuard> m_guards;
};

} // namespace nexit
