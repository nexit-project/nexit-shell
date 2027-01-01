#pragma once

#include "core/layout.h"
#include "core/shell_controller.h"

#include <QAbstractListModel>
#include <QPointer>
#include <QVariantAnimation>

#include <functional>
#include <memory>

namespace nexit {

/// One slot of the Dock.
class DockEntry : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("made by the shell")
    Q_PROPERTY(QString key MEMBER key CONSTANT)
    Q_PROPERTY(QString kind MEMBER kind CONSTANT) ///< app, separator, folder, minimized or trash.
    Q_PROPERTY(QString appId MEMBER appId CONSTANT)
    Q_PROPERTY(int windowId MEMBER windowId CONSTANT)
    Q_PROPERTY(QString label MEMBER label NOTIFY stateChanged)
    Q_PROPERTY(QString iconName MEMBER iconName NOTIFY stateChanged)
    Q_PROPERTY(bool running MEMBER running NOTIFY stateChanged)
    Q_PROPERTY(bool bouncing MEMBER bouncing NOTIFY stateChanged)
    Q_PROPERTY(bool pinned MEMBER pinned NOTIFY stateChanged)
    Q_PROPERTY(double left MEMBER left NOTIFY placeChanged) ///< Relative to the resting content.
    Q_PROPERTY(double width MEMBER width NOTIFY placeChanged)
    Q_PROPERTY(double scale MEMBER scale NOTIFY placeChanged)
    Q_PROPERTY(bool removing MEMBER removing NOTIFY placeChanged) ///< Pulled out: takes no room.
    Q_PROPERTY(double shift MEMBER shift NOTIFY shiftChanged) ///< How far from `left` it is on its way there.
    Q_PROPERTY(bool fresh MEMBER fresh NOTIFY shiftChanged)   ///< It has just come: it grows.

public:
    QString key, kind, appId, label, iconName;
    int windowId = -1;
    bool running = false, launching = false, bouncing = false, pinned = false, removing = false;
    double left = 0, width = 0, scale = 1, shift = 0;
    bool fresh = false;

    [[nodiscard]] bool separator() const { return kind == QLatin1String("separator"); }

signals:
    void stateChanged();
    void placeChanged();
    void shiftChanged();
};

/// What is in the Dock, and where. Left to right: pinned apps │ other running
/// apps │ folders, minimized windows, Trash.
class DockModel : public QAbstractListModel {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(nexit::ShellController *shell READ shell WRITE setShell NOTIFY shellChanged REQUIRED)
    Q_PROPERTY(double availableWidth MEMBER m_available WRITE setAvailableWidth NOTIFY layoutChanged_)
    Q_PROPERTY(double pointerX MEMBER m_pointerX WRITE setPointerX NOTIFY layoutChanged_) ///< NaN: none yet.
    Q_PROPERTY(double hover MEMBER m_hover WRITE setHover NOTIFY layoutChanged_)
    Q_PROPERTY(bool trashFull MEMBER m_trashFull WRITE setTrashFull NOTIFY layoutChanged_)
    Q_PROPERTY(QString removingAppId MEMBER m_removing WRITE setRemovingAppId NOTIFY layoutChanged_)

    Q_PROPERTY(double iconSize READ iconSize NOTIFY layoutChanged_)
    Q_PROPERTY(double barRadius READ barRadius NOTIFY layoutChanged_)
    Q_PROPERTY(double baseLeft READ baseLeft NOTIFY layoutChanged_)
    Q_PROPERTY(double barLeft READ barLeft NOTIFY layoutChanged_)
    Q_PROPERTY(double barWidth READ barWidth NOTIFY layoutChanged_)
    /// 0..1 while icons make room or close a gap.
    Q_PROPERTY(double glide READ glide NOTIFY layoutChanged_)
    Q_PROPERTY(double tallest READ tallest NOTIFY layoutChanged_)

public:
    explicit DockModel(QObject *parent = nullptr);

    [[nodiscard]] ShellController *shell() const { return m_shell; }
    void setShell(ShellController *shell);
    void setAvailableWidth(double v) { set(m_available, v); }
    void setPointerX(double v) { set(m_pointerX, v); }
    void setHover(double v) { set(m_hover, v); }
    void setTrashFull(bool v)
    {
        m_trashFull = v;
        sync();
    }
    void setRemovingAppId(const QString &v) { glideAfter([&] { set(m_removing, v); }); }

    [[nodiscard]] double iconSize() const { return m_metrics.iconSize; }
    [[nodiscard]] double barRadius() const { return m_metrics.barRadius(); }
    [[nodiscard]] double baseLeft() const { return m_baseLeft; }
    [[nodiscard]] double barLeft() const { return m_baseLeft + m_left - inset() + m_barShift * (1 - glide()); }
    [[nodiscard]] double barWidth() const { return m_width + inset() * 2 + m_barGrowth * (1 - glide()); }
    [[nodiscard]] double glide() const { return m_glide; }
    [[nodiscard]] double tallest() const { return m_tallest; }

    [[nodiscard]] int rowCount(const QModelIndex &parent = {}) const override;
    [[nodiscard]] QVariant data(const QModelIndex &index, int role) const override;
    [[nodiscard]] QHash<int, QByteArray> roleNames() const override;

    Q_INVOKABLE void tap(const QString &key);
    Q_INVOKABLE [[nodiscard]] QVariantList menuFor(const QString &key) const;
    Q_INVOKABLE void menuAction(const QString &key, const QString &action);
    /// A pinned app is dragged to `x` (relative to the resting content).
    Q_INVOKABLE void dragTo(const QString &appId, double x);
    /// The icon below `x`, if it is one that grows.
    Q_INVOKABLE [[nodiscard]] nexit::DockEntry *entryAt(double x) const;

signals:
    void shellChanged();
    void layoutChanged_();
    /// Klara Files has to show one: Downloads, Trash or Applications.
    void placeWanted(const QString &name);
    void emptyTrashWanted();

private:
    template<class T> void set(T &field, const T &v)
    {
        if (field == v) return;
        field = v;
        layOut();
    }
    [[nodiscard]] double inset() const { return m_metrics.padding - m_metrics.gap / 2; }
    [[nodiscard]] DockEntry *find(const QString &key) const;
    void sync();
    void replaceRows();
    /// Makes a change, then lets everything slide from where it was.
    void glideAfter(const std::function<void()> &change);
    void layOut();

    QPointer<ShellController> m_shell;
    QVariantAnimation m_slide;
    double m_glide = 1, m_barShift = 0, m_barGrowth = 0;
    std::vector<std::unique_ptr<DockEntry>> m_rows;
    DockMetrics m_metrics;
    QString m_removing;
    bool m_trashFull = false;
    double m_available = 1440, m_pointerX, m_hover = 0;
    double m_baseLeft = 0, m_left = 0, m_width = 0, m_tallest = 54;
};

} // namespace nexit
