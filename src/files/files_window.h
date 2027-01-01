#pragma once

#include "entry_list.h"
#include "places.h"
#include "task.h"

#include <QFileSystemWatcher>
#include <QStack>
#include <QTimer>
#include <QVariantList>

#include <atomic>
#include <functional>
#include <memory>
#include <vector>

namespace nexit {

/// A folder in the Columns view.
class FilesColumn : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("made by Klara Files")
    Q_PROPERTY(QString path READ path CONSTANT)
    Q_PROPERTY(nexit::EntryList *entries READ entries CONSTANT)
    Q_PROPERTY(bool loading MEMBER loading NOTIFY changed)
    Q_PROPERTY(QString open MEMBER open NOTIFY changed)   ///< The folder in it that is the next column.
    Q_PROPERTY(bool active MEMBER active NOTIFY changed)  ///< It has the deepest selection.

public:
    FilesColumn(QString path, const Selection &selection) : m_path(std::move(path)), m_entries(selection) {}

    [[nodiscard]] QString path() const { return m_path; }
    [[nodiscard]] EntryList *entries() { return &m_entries; }
    bool loading = true, active = false;
    QString open;

signals:
    void changed();
    /// The keyboard went to this entry.
    void reveal(int index);

private:
    QString m_path;
    EntryList m_entries;
};

class ColumnList : public QAbstractListModel {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(int count READ count NOTIFY countChanged)

public:
    using QAbstractListModel::QAbstractListModel;

    std::vector<std::unique_ptr<FilesColumn>> columns;
    void truncate(int n);
    void append(std::unique_ptr<FilesColumn> column);

    [[nodiscard]] int count() const { return static_cast<int>(columns.size()); }
    [[nodiscard]] int rowCount(const QModelIndex &parent = {}) const override { return parent.isValid() ? 0 : count(); }
    [[nodiscard]] QVariant data(const QModelIndex &index, int role) const override;
    [[nodiscard]] QHash<int, QByteArray> roleNames() const override { return {{Qt::UserRole + 1, "column"}}; }

signals:
    void countChanged();
};

/// One window of Klara Files: where it is, its history, view and selection.
class FilesWindow : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("made by Klara Files")
    Q_PROPERTY(QString path READ path NOTIFY pathChanged)
    Q_PROPERTY(QVariantList crumbs READ crumbs NOTIFY pathChanged) ///< {path, title, icon}, from the root.
    Q_PROPERTY(QString title READ title NOTIFY changed)
    Q_PROPERTY(View view READ view WRITE setView NOTIFY changed)
    Q_PROPERTY(Sort sort READ sort NOTIFY changed)
    Q_PROPERTY(bool ascending MEMBER m_ascending NOTIFY changed)
    Q_PROPERTY(bool sidebar MEMBER m_sidebar NOTIFY changed)
    Q_PROPERTY(bool canGoBack READ canGoBack NOTIFY changed)
    Q_PROPERTY(bool canGoForward READ canGoForward NOTIFY changed)
    Q_PROPERTY(QString query MEMBER m_query NOTIFY changed) ///< Of a search; empty: none.
    Q_PROPERTY(bool searching MEMBER m_searching NOTIFY changed)
    Q_PROPERTY(bool loading READ loading NOTIFY changed)
    Q_PROPERTY(QString renaming MEMBER m_renaming NOTIFY changed) ///< The path whose name is being edited.
    Q_PROPERTY(QString status READ status NOTIFY changed)
    Q_PROPERTY(QVariant shown READ shown NOTIFY changed) ///< The entry for a preview, if there is one.
    Q_PROPERTY(nexit::EntryList *entries READ entries CONSTANT)
    Q_PROPERTY(nexit::ColumnList *columns READ columns CONSTANT)
    Q_PROPERTY(bool choosing READ choosing CONSTANT) ///< Files are only chosen in it: no menus, no drags.
    Q_PROPERTY(int perRow MEMBER perRow) ///< Icons in a row, for the arrow keys.

public:
    enum View { Icons, List, Columns, Gallery };
    Q_ENUM(View)
    enum Sort { Name, Modified, Size, Kind }; ///< As FileSort.
    Q_ENUM(Sort)

    /// How new windows look.
    struct Look {
        View view = Icons;
        Sort sort = Name;
        bool hidden = false;

        /// ~/.config/klara/files.json
        static Look read(const QString &file);
    };

    FilesWindow(const Places &places, QString path, const Look &look, QObject *parent = nullptr);
    ~FilesWindow() override;

    [[nodiscard]] QString path() const { return m_path; }
    [[nodiscard]] QVariantList crumbs() const;
    [[nodiscard]] QString title() const;
    [[nodiscard]] View view() const { return m_view; }
    [[nodiscard]] Sort sort() const { return m_sort; }
    [[nodiscard]] bool canGoBack() const { return !m_back.isEmpty(); }
    [[nodiscard]] bool canGoForward() const { return !m_forward.isEmpty(); }
    [[nodiscard]] bool isSearching() const { return !m_query.isEmpty(); }
    [[nodiscard]] bool ascending() const { return m_ascending; }
    [[nodiscard]] bool showsHidden() const { return m_hidden; }
    [[nodiscard]] bool showsSidebar() const { return m_sidebar; }
    [[nodiscard]] bool loading() const { return !m_cache.contains(m_path); }
    [[nodiscard]] QString renaming() const { return m_renaming; }
    [[nodiscard]] QString status() const;
    [[nodiscard]] QVariant shown() const;
    [[nodiscard]] EntryList *entries() { return &m_entries; }
    [[nodiscard]] ColumnList *columns() { return &m_columns; }
    [[nodiscard]] const Selection &selection() const { return m_selection; }
    /// Also in other columns.
    [[nodiscard]] FileList selected() const;
    /// The folder in front of the person: in the Columns view the last one.
    [[nodiscard]] QString folder() const { return m_view == Columns && m_columns.count() ? m_columns.columns.back()->path() : m_path; }
    int perRow = 1;

    // In a file chooser
    /// Only to choose from what `shows` lets through, one or `many` at once.
    void choose(std::function<bool(const FileEntry &)> shows, bool many);
    [[nodiscard]] bool choosing() const { return static_cast<bool>(m_shows); }
    [[nodiscard]] bool manyAtOnce() const { return m_many; }
    /// `shows` has changed its mind.
    void refilter();

    Q_INVOKABLE void go(const QString &path) { goTo(path, true); }
    void leave(const QString &to) { goTo(to, false); } ///< Not for the history.
    Q_INVOKABLE void goBack();
    Q_INVOKABLE void goForward();
    Q_INVOKABLE void goUp();
    Q_INVOKABLE void setView(nexit::FilesWindow::View v);
    Q_INVOKABLE void sortBy(nexit::FilesWindow::Sort s); ///< Twice: the other way round.
    Q_INVOKABLE void search(const QString &query);
    void toggleSidebar();
    void toggleHidden();

    /// `column` is the one it is in; -1 outside of the Columns view.
    Q_INVOKABLE void click(const QString &path, int column, bool toggle = false, bool range = false);
    Q_INVOKABLE [[nodiscard]] bool isSelected(const QString &path) const { return m_selection.contains(path); }
    Q_INVOKABLE void clearSelection();
    void selectAll();
    /// Now if they are there, else as soon as they appear.
    void select(const QStringList &paths, bool rename = false);
    void startRename(const QString &path);
    Q_INVOKABLE void endRename();
    bool arrow(int dx, int dy);

    /// Files have changed.
    void reload();

signals:
    void changed();
    void pathChanged();
    /// The keyboard went to this entry.
    void reveal(int index);
    void clicked(const QString &path);

private:
    void goTo(const QString &path, bool record);
    void update();
    void selectionChanged();
    void columnSelect(int column, const QString &path);
    void columnArrow(int dx, int dy);
    void openColumn(const QString &path);
    void sortColumn(FilesColumn &column);
    void startColumns(const QString &path);
    void applyPending();
    void stopSearch();
    [[nodiscard]] FileList here() const;
    [[nodiscard]] FileList sortedList(const FileList &list) const;
    Task<> load(QString path);

    const Places &m_places;
    QString m_path;
    QStack<QString> m_back, m_forward;
    View m_view;
    Sort m_sort;
    std::function<bool(const FileEntry &)> m_shows;
    bool m_many = true;
    bool m_hidden, m_ascending = true, m_sidebar = true;
    Selection m_selection;
    QString m_renaming;
    EntryList m_entries{m_selection};
    ColumnList m_columns;

    QHash<QString, FileList> m_cache; ///< As they come, not sorted.
    QHash<QString, int> m_asked;      ///< The last request for a folder; older answers do not count.
    QStringList m_pending;
    bool m_pendingRename = false;
    qint64 m_free = -1;
    QFileSystemWatcher m_watcher;
    QTimer m_settle;

    QString m_query;
    bool m_searching = false;
    FileList m_results;
    std::shared_ptr<std::atomic_bool> m_stopSearch;
};

} // namespace nexit
