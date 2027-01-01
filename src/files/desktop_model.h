#pragma once

#include "entry_list.h"
#include "task.h"

#include <QFileSystemWatcher>
#include <QRectF>
#include <QTimer>

namespace nexit {

/// Places for icons: from the top right corner down, then to the left.
struct DesktopGrid {
    QRectF area;
    static constexpr QSizeF kCell{100, 104};

    [[nodiscard]] int rows() const;
    [[nodiscard]] int columns() const;
    [[nodiscard]] QPointF slot(int index) const { return cell(index / rows(), index % rows()); }
    /// The cell nearest to one at `p`.
    [[nodiscard]] QPointF snap(QPointF p) const;
    /// Those that were dragged are where they were dropped; the others take
    /// the first free cells.
    [[nodiscard]] QList<QPointF> layOut(const FileList &entries, const QHash<QString, QPointF> &positions) const;

private:
    [[nodiscard]] QPointF cell(int column, int row) const;
};

/// The icons on the desktop: what is in the Desktop folder.
class DesktopModel : public EntryList {
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("made by Klara Files")
    Q_PROPERTY(QString path READ path CONSTANT)
    Q_PROPERTY(QRectF area MEMBER m_area WRITE setArea NOTIFY changed)
    Q_PROPERTY(QString renaming MEMBER m_renaming NOTIFY changed)

public:
    static constexpr int SpotRole = EntryList::Selected + 1; ///< `spot`: the top left of its cell.

    explicit DesktopModel(QString path, QObject *parent = nullptr);

    [[nodiscard]] QString path() const { return m_path; }
    void setArea(const QRectF &area);
    [[nodiscard]] const Selection &selection() const { return m_own; }
    [[nodiscard]] FileList selected() const { return m_own.of(entries()); }

    Q_INVOKABLE void click(const QString &path, bool toggle = false, bool range = false);
    Q_INVOKABLE [[nodiscard]] bool isSelected(const QString &path) const { return m_own.contains(path); }
    Q_INVOKABLE [[nodiscard]] QStringList selectedPaths() const { return m_own.paths.values(); }
    Q_INVOKABLE void clearSelection();
    /// The icons a rectangle touches, and `more`.
    Q_INVOKABLE void selectIn(const QRectF &rect, const QStringList &more);
    void selectAll();
    void select(const QStringList &paths, bool rename = false);
    void step(int delta);
    void startRename(const QString &path);
    Q_INVOKABLE void endRename();

    /// Our own icons, dropped somewhere else: `dragged` is now at `to`.
    void moveIcons(const QStringList &paths, const QString &dragged, QPointF to);
    /// Where files that are about to come will be, from `at` down.
    void expect(const QStringList &names, QPointF at);
    void arrange(); ///< Forgets what was dragged.
    void reload() { load().detach(); }

    [[nodiscard]] QVariant data(const QModelIndex &index, int role) const override;
    [[nodiscard]] QHash<int, QByteArray> roleNames() const override;

signals:
    void changed();

private:
    Task<> load();
    void layOut();
    void applyPending();
    void selectionMoved();

    QString m_path, m_renaming;
    QRectF m_area{0, 0, 1424, 768};
    Selection m_own;
    QHash<QString, QPointF> m_positions;
    QList<QPointF> m_spots;
    QStringList m_pending;
    bool m_pendingRename = false;
    int m_asked = 0;
    QFileSystemWatcher m_watcher;
    QTimer m_settle;
};

} // namespace nexit
