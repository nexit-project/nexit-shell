#pragma once

#include "core/shell_controller.h"
#include "search/clipboard_history.h"
#include "search/search.h"
#include "session/session.h"
#include "ui/wallpapers.h"
#include "ui/window_switcher.h"

#include <QKeyEvent>
#include <QQmlEngine>
#include <QTimer>

namespace nexit {

/// The desktop as QML sees it: the shell, the look, panels and the keys that
/// work everywhere.
class Sora : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(nexit::ShellController *shell READ shell CONSTANT)
    Q_PROPERTY(nexit::WindowSwitcher *switcher READ switcher CONSTANT)
    /// Grows whenever the shell changes, for bindings on its functions.
    Q_PROPERTY(int revision READ revision NOTIFY revisionChanged)
    Q_PROPERTY(bool dark MEMBER m_dark WRITE setDark NOTIFY lookChanged)
    Q_PROPERTY(bool reduceTransparency MEMBER m_reduceTransparency WRITE setReduceTransparency NOTIFY lookChanged)
    Q_PROPERTY(bool wallpaperDark READ wallpaperDark NOTIFY wallpaperChanged) ///< Text on it is white.
    Q_PROPERTY(QString picture READ picture NOTIFY wallpaperChanged)          ///< The wallpaper, for `wallpaper`.
    Q_PROPERTY(QVariantList wallpapers READ wallpapers NOTIFY wallpaperChanged) ///< {id, name, picture, chosen}
    Q_PROPERTY(double pointsPerPixel READ pointsPerPixel CONSTANT)
    Q_PROPERTY(QString clockText READ clockText NOTIFY clockChanged)
    Q_PROPERTY(QString version READ version CONSTANT)
    /// The windows have gone to the edges of the screen.
    Q_PROPERTY(bool menuOpen MEMBER m_menuOpen NOTIFY menuOpenChanged) ///< Keys are for a glass menu.
    Q_PROPERTY(bool desktopShown MEMBER m_desktopShown WRITE showDesktop NOTIFY desktopShownChanged)
    Q_PROPERTY(QString panel READ panel NOTIFY panelChanged) ///< about, help, force_quit, wallpaper or empty.
    Q_PROPERTY(QVariantMap panelApp READ panelApp NOTIFY panelChanged)

public:
    Sora(ShellController *shell, const QStringList &wallpapers, QObject *parent = nullptr); ///< Folders with them.
    ~Sora() override;

    /// The one that `main` made.
    static Sora *create(QQmlEngine *, QJSEngine *);

    [[nodiscard]] ShellController *shell() const { return m_shell; }
    [[nodiscard]] WindowSwitcher *switcher() { return &m_switcher; }
    [[nodiscard]] int revision() const { return m_revision; }
    void setDark(bool v);
    [[nodiscard]] bool dark() const { return m_dark; }
    void setReduceTransparency(bool v);
    [[nodiscard]] bool wallpaperDark() const { return m_wallpapers.darkAbove(); }
    [[nodiscard]] QString picture() const;
    [[nodiscard]] QVariantList wallpapers() const;
    Q_INVOKABLE void chooseWallpaper(const QString &id) { m_wallpapers.choose(id); }
    /// The person looks for a picture of their own.
    Q_INVOKABLE void browseWallpaper();
    [[nodiscard]] double pointsPerPixel() const;
    [[nodiscard]] QString clockText() const;
    [[nodiscard]] QString version() const;
    [[nodiscard]] QString panel() const { return m_panel; }
    [[nodiscard]] QVariantMap panelApp() const { return m_panelAppId.isEmpty() ? QVariantMap() : m_shell->app(m_panelAppId); }

    void showDesktop(bool on);
    /// Shift slows some animations down.
    Q_INVOKABLE [[nodiscard]] bool slow() const;
    Q_INVOKABLE void openPanel(const QString &kind, const QString &appId = {});
    Q_INVOKABLE void closePanel() { openPanel({}); }
    /// A choice in the menu with this index in `shell.menus`.
    Q_INVOKABLE void menuAction(int menu, const QString &id);
    /// Everywhere, then those of the app the panel is for: {label, keys}.
    Q_INVOKABLE [[nodiscard]] QVariantList helpLines() const;
    /// {rect, title, workspace}; empty if there is no such window.
    Q_INVOKABLE [[nodiscard]] QVariantMap windowInfo(int id) const;
    /// The Wayland surface inside a window; null for a simulated one.
    Q_INVOKABLE [[nodiscard]] QObject *surfaceOf(int windowId) const;
    Q_INVOKABLE [[nodiscard]] QUrl wallpaper(const QString &picture, const QString &kind, double width, double height, double ratio) const;
    Q_INVOKABLE [[nodiscard]] double easeOutCubic(double t) const;

    /// Leaving and sleeping are its business, and its questions come first.
    void setSession(Session *session);

    void setSearch(Search *search);
    void setClipboard(ClipboardHistory *history) { m_history = history; }

    /// Before anybody has logged in no key does anything.
    void setLoginWindow() { m_loginWindow = true; }

    /// Global keys, before any program gets them. True: not for programs.
    bool handleKey(const QKeyEvent &event);
    std::function<QObject *(int)> surfaces;

signals:
    void revisionChanged();
    void lookChanged();
    void clockChanged();
    void wallpaperChanged();
    void panelChanged();
    void desktopShownChanged();
    void menuOpenChanged();

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    void onSystemAction(const QString &id);
    bool onAppAction(const QString &appId, const QString &action);
    [[nodiscard]] QString appShortcut(int key, Qt::KeyboardModifiers mods) const;

    ShellController *m_shell;
    Session *m_session = nullptr;
    Search *m_search = nullptr;
    ClipboardHistory *m_history = nullptr;
    WindowSwitcher m_switcher;
    Wallpapers m_wallpapers;
    QTimer m_minute;
    QString m_panel, m_panelAppId;
    int m_revision = 0;
    bool m_menuOpen = false, m_loginWindow = false;
    bool m_desktopShown = false;
    std::pair<int, std::size_t> m_before; ///< Focus and windows when they went.
    bool m_dark = false, m_reduceTransparency = false;
};

} // namespace nexit
