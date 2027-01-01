#pragma once

#include "core/shell_controller.h"

#include <QAbstractListModel>
#include <QPointer>

#include <map>
#include <memory>

namespace nexit {

/// One window as the UI follows it. It reports transitions as signals; the QML
/// around it (WindowFrame.qml) decides how they look.
class TrackedWindow : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("made by the shell")
    Q_PROPERTY(int windowId READ windowId CONSTANT)
    Q_PROPERTY(QString appId READ appId CONSTANT)
    Q_PROPERTY(QString appName READ appName CONSTANT)
    Q_PROPERTY(QString iconName READ iconName CONSTANT)
    Q_PROPERTY(QString title READ title NOTIFY updated)
    Q_PROPERTY(QRectF rect READ rect NOTIFY updated)
    Q_PROPERTY(int workspace READ workspace NOTIFY updated)
    Q_PROPERTY(bool minimized READ minimized NOTIFY updated)
    Q_PROPERTY(bool zoomed READ zoomed NOTIFY updated)
    Q_PROPERTY(bool fullscreen READ fullscreen NOTIFY updated)
    Q_PROPERTY(QString snapName READ snapName NOTIFY updated)
    Q_PROPERTY(bool fixedSize READ fixedSize NOTIFY updated)
    Q_PROPERTY(bool dialog READ dialog NOTIFY updated)
    Q_PROPERTY(bool initial READ initial CONSTANT)
    Q_PROPERTY(int z READ z NOTIFY zChanged)

public:
    TrackedWindow(ShellWindow w, const ShellController &shell, bool initial, QObject *parent);

    [[nodiscard]] int windowId() const { return m_w.id; }
    [[nodiscard]] QString appId() const { return m_w.appId; }
    [[nodiscard]] QString appName() const { return m_appName; }
    [[nodiscard]] QString iconName() const { return m_iconName; }
    [[nodiscard]] QString title() const { return m_w.title; }
    [[nodiscard]] QRectF rect() const { return m_w.rect; }
    [[nodiscard]] int workspace() const { return m_w.workspace; }
    [[nodiscard]] bool minimized() const { return m_w.minimized; }
    [[nodiscard]] bool zoomed() const { return m_w.zoomed; }
    [[nodiscard]] bool fullscreen() const { return m_w.fullscreen; }
    [[nodiscard]] QString snapName() const { return m_w.snap ? m_w.snap->name() : QString(); }
    [[nodiscard]] bool fixedSize() const { return m_fixed; }
    [[nodiscard]] bool dialog() const { return m_dialog; }
    [[nodiscard]] bool initial() const { return m_initial; }
    [[nodiscard]] int z() const { return m_z; }
    [[nodiscard]] bool closing() const { return m_closing; }

    void update(const ShellWindow &w, const ShellController &shell);
    void setZ(int z);
    void close();

signals:
    void updated();
    void zChanged();
    /// Zoom, fullscreen or snap is about to change the rect: `rect` still has
    /// the old one.
    void modeAboutToChange();
    void modeChanged();
    /// The rect follows the pointer.
    void dragged();
    void minimizing();
    void restoring();
    /// The window is gone; `WindowModel::release` ends its ghost.
    void closed();

private:
    ShellWindow m_w;
    QString m_appName, m_iconName;
    bool m_fixed = false, m_dialog = false, m_initial, m_closing = false;
    int m_z = 0;
};

/// All windows, those fading out included, in an order that never changes, so
/// their items stay alive; `z` has the stacking.
class WindowModel : public QAbstractListModel {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(nexit::ShellController *shell READ shell WRITE setShell NOTIFY shellChanged REQUIRED)

public:
    enum Role { WindowRole = Qt::UserRole + 1 };
    using QAbstractListModel::QAbstractListModel;

    [[nodiscard]] ShellController *shell() const { return m_shell; }
    void setShell(ShellController *shell);

    [[nodiscard]] int rowCount(const QModelIndex &parent = {}) const override;
    [[nodiscard]] QVariant data(const QModelIndex &index, int role) const override;
    [[nodiscard]] QHash<int, QByteArray> roleNames() const override;

    /// The closing animation of this window is over.
    Q_INVOKABLE void release(int windowId);
    /// The windows a Spread of `appId` (empty: Overview) has now.
    Q_INVOKABLE [[nodiscard]] QVariantList spreadIds(const QString &appId) const;
    /// Their places by id; each stays on its monitor.
    Q_INVOKABLE [[nodiscard]] QVariantMap spreadTargets(const QVariantList &ids, const QRectF &primaryArea) const;

signals:
    void shellChanged();

private:
    void sync();
    [[nodiscard]] TrackedWindow *find(int id) const;

    QPointer<ShellController> m_shell;
    std::vector<std::unique_ptr<TrackedWindow>> m_rows;
    std::vector<int> m_order; ///< Bottom to top, ghosts where they were.
    bool m_initial = true;
};

} // namespace nexit
