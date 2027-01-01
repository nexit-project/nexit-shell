#pragma once

#include "core/shell_controller.h"

#include <QKeyEvent>
#include <QTimer>

namespace nexit {

/// Alt+Tab: the windows of all Workspaces, last used first. It stays open
/// while Alt (or Super) is held; letting go shows the chosen window.
class WindowSwitcher : public QObject {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(bool visible READ visible NOTIFY changed)
    Q_PROPERTY(int selected READ selected NOTIFY changed)
    Q_PROPERTY(QVariantList windows READ windows NOTIFY changed)

public:
    explicit WindowSwitcher(ShellController *shell, QObject *parent = nullptr);

    [[nodiscard]] bool isOpen() const { return !m_ids.isEmpty(); }
    /// A quick Alt+Tab changes the window without showing anything.
    [[nodiscard]] bool visible() const { return isOpen() && m_shown; }
    [[nodiscard]] int selected() const { return isOpen() ? m_ids[m_index] : -1; }
    [[nodiscard]] QVariantList windows() const;
    [[nodiscard]] QList<int> ids() const { return m_ids; }

    /// Whether a press of Tab opens it; `repeat` only says so.
    bool opens(int key, bool alt, bool super, bool ctrl, bool shift, bool repeat = false);
    /// While it is open every key is for it.
    bool handleKey(int key, bool press, bool alt, bool super, bool shift);

    Q_INVOKABLE void select(int windowId);
    /// Shows the chosen window.
    Q_INVOKABLE void commit();
    Q_INVOKABLE void cancel();

signals:
    void changed();

private:
    void follow();
    void open(bool back);
    void step(int by);
    [[nodiscard]] int root(int id) const;
    [[nodiscard]] QList<int> candidates() const;

    ShellController *m_shell;
    QList<int> m_recent; ///< Last used first.
    QList<int> m_ids;
    int m_index = 0;
    bool m_bySuper = false, m_shown = false;
    QTimer m_show;
};

} // namespace nexit
