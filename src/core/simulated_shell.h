#pragma once

#include "shell_controller.h"

#include <QHash>
#include <QPointer>
#include <QTimer>

#include <chrono>

namespace nexit {

/// In-process stand-in for the compositor: fakes launch latency and windows so
/// the whole desktop can be developed on any system. A real backend derives
/// from it and uses the protected hooks.
class SimulatedShell : public ShellController {
    Q_OBJECT
    QML_ANONYMOUS

public:
    SimulatedShell(std::vector<AppEntry> catalog, QStringList pinned,
                   std::chrono::milliseconds launchDelay = std::chrono::milliseconds(1500), QObject *parent = nullptr);

    const std::vector<AppEntry> &catalog() const override { return m_catalog; }
    QStringList pinnedAppIds() const override { return m_pinned; }
    std::vector<std::pair<QString, AppRunState>> runningApps() const override { return m_running; }
    const std::vector<ShellWindow> &windows() const override { return m_windows; }
    QString focusedAppId() const override { return m_focused; }
    const ShellWindow *focusedWindow() const override;

    int workspaceCount() const override { return m_workspaceCount; }
    int currentWorkspace() const override { return m_workspace; }
    void switchWorkspace(int index) override;
    void addWorkspace() override;
    void removeWorkspace(int index) override;
    void moveWindowToWorkspace(int windowId, int workspace) override;

    bool spreadActive() const override { return m_spreadActive; }
    QString spreadAppId() const override { return m_spreadApp; }
    void requestSpread(const QString &appId = {}) override;
    void dismissSpread() override;

    void launch(const QString &appId) override;
    void activate(const QString &appId) override;
    void quit(const QString &appId) override;
    void forceQuit(const QString &appId) override;
    int openWindow(const QString &appId, const QString &title = {}, std::optional<QRectF> rect = std::nullopt) override;
    void setWindowTitle(int windowId, const QString &title) override;
    void focusDesktop() override;
    void focusWindow(int windowId) override;
    void minimizeWindow(int windowId) override;
    void restoreWindow(int windowId) override;
    void closeWindow(int windowId) override;
    void moveWindow(int windowId, QPointF delta, std::optional<QPointF> at = std::nullopt) override;
    void snapWindow(int windowId, std::optional<SnapZone> zone, std::optional<QRectF> on = std::nullopt) override;
    void resizeWindow(int windowId, const QRectF &rect) override;
    void toggleZoom(int windowId) override;
    void toggleFullscreen(int windowId) override;
    void setPinned(const QString &appId, bool pinned) override;
    void movePinned(const QString &appId, int toIndex) override;
    void performMenuAction(const QString &appId, const QString &actionId) override;
    bool anyHidden() const override;

    void setScreen(QSizeF screen, QRectF workArea) override;
    QSizeF screenSize() const override { return m_screen; }
    QRectF workArea() const override { return m_workArea; }
    std::vector<ShellScreen> screens() const override { return m_screens.empty() ? ShellController::screens() : m_screens; }

protected:
    /// Monitors came, went or moved. Windows stay on theirs; those of one that
    /// is gone come to the primary.
    void setScreens(std::vector<ShellScreen> list);

    /// The id the next window will have.
    [[nodiscard]] int nextWindowId() const { return m_nextWindowId; }
    /// Adds the app, or replaces the one with its id.
    void putApp(AppEntry app);
    /// nullopt: it does not run any more.
    void setRunState(const QString &appId, std::optional<AppRunState> state);
    [[nodiscard]] std::optional<AppRunState> runStateOf(const QString &appId) const;
    /// The program chose this rect itself.
    void setWindowRect(int windowId, const QRectF &rect);

private:
    ShellWindow *byId(int id);
    AppRunState *runState(const QString &appId);
    int addWindow(const QString &appId, const QString &title = {}, std::optional<QRectF> rect = std::nullopt);
    void raise(ShellWindow &w);
    void putOnTop(int id);
    void raiseWithDialogs(int id, QSet<int> &seen);
    void focusTopmost();
    void refit();
    void end(const QString &appId);
    void endSpread();
    template<class Pred> void hide(Pred which);
    [[nodiscard]] QRectF reachable(const QRectF &r) const;

    std::chrono::milliseconds m_launchDelay;
    std::vector<AppEntry> m_catalog;
    QStringList m_pinned;
    std::vector<std::pair<QString, AppRunState>> m_running;
    std::vector<ShellWindow> m_windows;
    std::vector<ShellScreen> m_screens;
    QHash<QString, QPointer<QTimer>> m_launchTimers;
    QString m_focused = kFilesAppId;
    std::optional<int> m_chosen; ///< The window chosen last; a dialog of it may lie above.
    QSet<int> m_hidden;          ///< Put away by Hide; Show All brings these back.
    QString m_spreadApp;
    bool m_spreadActive = false;
    int m_nextWindowId = 1;
    int m_workspaceCount = 2;
    int m_workspace = 0;
    QSizeF m_screen{1440, 900};
    QRectF m_workArea{0, 30, 1440, 780};
};

} // namespace nexit
