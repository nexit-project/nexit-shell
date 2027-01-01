#pragma once

#include "file_entry.h"

#include <QAbstractListModel>
#include <QPointF>
#include <QSet>
#include <QtQmlIntegration/qqmlintegration.h>

namespace nexit {

/// What is selected among entries, with the usual clicks: only this one, one
/// more (Ctrl), all from the last one (Shift).
class Selection {
public:
    QSet<QString> paths;
    QString anchor;

    [[nodiscard]] bool contains(const QString &path) const { return paths.contains(path); }
    void click(const QString &path, const FileList &order, bool toggle = false, bool range = false);
    void only(const QString &path);
    void set(const QStringList &these);
    void clear();
    /// Arrow keys: `delta` from the last one. The index it is at now, or -1.
    qsizetype step(const FileList &order, qsizetype delta);
    [[nodiscard]] FileList of(const FileList &order) const;
};

/// Sorted entries for a view. A change keeps the items of those that stay, so
/// a drag, a rename or the scrolling goes on.
class EntryList : public QAbstractListModel {
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("made by Klara Files")
    Q_PROPERTY(int count READ count NOTIFY countChanged)

public:
    enum Role { Entry = Qt::UserRole + 1, Selected };

    explicit EntryList(const Selection &selection, QObject *parent = nullptr) : QAbstractListModel(parent), m_selection(selection) {}

    [[nodiscard]] const FileList &entries() const { return m_entries; }
    [[nodiscard]] int count() const { return static_cast<int>(m_entries.size()); }
    Q_INVOKABLE [[nodiscard]] int indexOf(const QString &path) const;
    [[nodiscard]] bool has(const QString &path) const { return m_paths.contains(path); }
    void set(const FileList &list);
    void selectionChanged();

    [[nodiscard]] int rowCount(const QModelIndex &parent = {}) const override { return parent.isValid() ? 0 : count(); }
    [[nodiscard]] QVariant data(const QModelIndex &index, int role) const override;
    [[nodiscard]] QHash<int, QByteArray> roleNames() const override;

signals:
    void countChanged();

protected:
    const Selection &m_selection;

private:
    FileList m_entries;
    QSet<QString> m_paths;
};

} // namespace nexit
