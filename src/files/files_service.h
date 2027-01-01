#pragma once

#include "core/shell_controller.h"
#include "desktop_model.h"
#include "disks.h"
#include "file_chooser.h"
#include "file_ops.h"
#include "files_window.h"
#include "open_with.h"
#include "places.h"

#include <QElapsedTimer>
#include <QKeyEvent>
#include <QPointer>
#include <QQmlEngine>
#include <QVariantMap>

#include <deque>
#include <map>
#include <memory>

namespace nexit {

/// Where the files of a user are.
struct FilesSetup {
    QString home = QDir::homePath();
    QString config = Places::defaultConfig();
    QString trash = FileOps::defaultTrash();
    QStringList data = dataDirs();
    DiskSource *disks = nullptr; ///< Lives longer than the service.
};

/// Klara Files: the windows with `appId == kFilesAppId`, the icons on the
/// desktop and everything that changes files.
///
/// What changes files can be undone, except deleting, which asks first.
class FilesService : public QObject {
    Q_OBJECT
    QML_NAMED_ELEMENT(Files)
    QML_SINGLETON
    Q_PROPERTY(nexit::DesktopModel *desktop READ desktop CONSTANT)
    Q_PROPERTY(bool desktopActive MEMBER m_desktopActive NOTIFY desktopActiveChanged) ///< Keys are for the desktop, not a window.
    Q_PROPERTY(bool trashFull MEMBER m_trashFull NOTIFY trashChanged)
    Q_PROPERTY(QString trash READ trash CONSTANT)
    Q_PROPERTY(QString downloads READ downloads CONSTANT)
    Q_PROPERTY(QVariantList sidebar READ sidebar NOTIFY sidebarChanged) ///< {title, items: [{title, icon, path, device, ejects}]};
                                                                                       ///< a disk that is not mounted has no path.
    Q_PROPERTY(QVariantList chooserSidebar READ chooserSidebar NOTIFY sidebarChanged)
    /// {number, title, message, icon, buttons, main, all}; empty: nothing is asked.
    Q_PROPERTY(QVariantMap dialog READ dialog NOTIFY dialogChanged)
    Q_PROPERTY(bool applyToAll MEMBER m_applyToAll NOTIFY dialogChanged)
    Q_PROPERTY(QVariantMap preview READ preview NOTIFY previewChanged) ///< {entry, index, count}
    Q_PROPERTY(QVariantMap info READ info NOTIFY infoChanged)
    Q_PROPERTY(nexit::ChooserSession *chooser READ chooser NOTIFY chooserChanged) ///< What a program asks for; null: nothing.
    Q_PROPERTY(QVariantMap progress READ progress NOTIFY progressChanged) ///< {label, done, total}

public:
    struct Dialog {
        QString title, message;
        QStringList buttons{QStringLiteral("OK")};
        int main = 0, cancel = 0;
        bool all = false; ///< Offers "Apply to All".
        QString icon = QStringLiteral("dialog-warning");
        int number = 0;
        Answer<std::pair<int, bool>> answer{}; ///< The button, and "Apply to All".
    };

    explicit FilesService(ShellController *shell, const FilesSetup &setup = {}, QObject *parent = nullptr);
    ~FilesService() override;

    /// The one that `main` made.
    static FilesService *create(QQmlEngine *, QJSEngine *);

    [[nodiscard]] DesktopModel *desktop() const { return m_desktop.get(); }
    [[nodiscard]] FileOps &ops() { return m_ops; }
    [[nodiscard]] const Places &places() const { return m_places; }
    [[nodiscard]] bool trashFull() const { return m_trashFull; }
    [[nodiscard]] QString trash() const { return m_ops.trashFiles(); }
    [[nodiscard]] QString downloads() const { return m_places.pathOf(Place::Downloads); }
    [[nodiscard]] QVariantList sidebar() const;
    [[nodiscard]] QVariantList chooserSidebar() const;
    [[nodiscard]] QVariantMap dialog() const;
    [[nodiscard]] QVariantMap preview() const;
    [[nodiscard]] QVariantMap info() const;
    [[nodiscard]] QVariantMap progress() const;

    // Windows
    Q_INVOKABLE [[nodiscard]] nexit::FilesWindow *windowFor(int windowId) const;
    /// The view of a closed window is gone.
    Q_INVOKABLE void release(int windowId);
    int openFolder(const QString &path, const QStringList &select = {});
    /// By its name, like "Downloads".
    Q_INVOKABLE void openPlace(const QString &name);
    int openPlace(Place p) { return openFolder(m_places.pathOf(p)); }
    /// In its folder, selected.
    void reveal(const QString &path) { openFolder(FileOps::parentOf(path), {path}); }
    Q_INVOKABLE void activateDesktop();
    Q_INVOKABLE void activateWindow(int windowId);
    /// The window with the keyboard; null if the desktop or another app has it.
    [[nodiscard]] FilesWindow *activeWindow() const;

    // Disks, by their device
    Q_INVOKABLE void openVolume(const QString &device, nexit::FilesWindow *window);
    Q_INVOKABLE void eject(const QString &device);

    // For the views; a null window is the desktop.
    Q_INVOKABLE void open(const QString &path, nexit::FilesWindow *window);
    Q_INVOKABLE [[nodiscard]] QVariantList selection(nexit::FilesWindow *window) const;
    /// Return in the name field. False: the name cannot be, it stays open.
    Q_INVOKABLE bool rename(const QString &path, const QString &name);
    Q_INVOKABLE [[nodiscard]] bool accepts(const QStringList &paths, const QString &dir) const;
    Q_INVOKABLE void drop(const QStringList &paths, const QString &dir, bool copy);
    /// On the empty desktop; `dragged` is the icon that is at `at` now.
    Q_INVOKABLE void dropOnDesktop(const QStringList &paths, const QString &dragged, QPointF at, bool copy);
    /// The menu for what is selected, or for the folder itself.
    Q_INVOKABLE QVariantList contextMenu(nexit::FilesWindow *window, bool background);
    Q_INVOKABLE [[nodiscard]] QVariantList openWithMenu();
    Q_INVOKABLE void contextAction(const QString &id);
    Q_INVOKABLE void emptyTrash();

    // Questions
    Answer<std::pair<int, bool>> ask(Dialog d);
    void alert(const QString &title, const QString &message = {});
    /// Asks the person for files, for a program.
    ChooserSession *choose(const ChooserRequest &request) { return m_chooser.choose(request, {FilesWindow::List, m_look.sort, m_look.hidden}); }
    [[nodiscard]] ChooserSession *chooser() const { return m_chooser.current(); }

    // Panels
    Q_INVOKABLE void answer(int button);
    Q_INVOKABLE void closePreview();
    Q_INVOKABLE [[nodiscard]] QSize pictureSize(const QString &path) const; ///< As it is shown; empty: unknown.
    Q_INVOKABLE void stepPreview(int by);
    Q_INVOKABLE void closeInfo();
    Q_INVOKABLE void setDefaultApp(int index); ///< Of `info.apps`.

    bool handleMenu(const QString &id);
    /// What the menus at the top can do with what is selected.
    [[nodiscard]] std::optional<MenuItemState> menuState(const QString &id) const;
    bool handleKey(const QKeyEvent &event);
    [[nodiscard]] bool asking() const { return !m_dialogs.empty(); }
    /// A text field has the keyboard.
    static bool typing();

signals:
    void desktopActiveChanged();
    void trashChanged();
    void sidebarChanged();
    void dialogChanged();
    void previewChanged();
    void infoChanged();
    void progressChanged();
    void chooserChanged();
    /// The person wants another picture on the desktop.
    void wallpaperWanted();
    /// Find: the search field of this window takes the keyboard.
    void findRequested(nexit::FilesWindow *window);

private:
    /// What a command is for.
    struct Target {
        QPointer<FilesWindow> window;
        FileList items;
        QString dir;
    };
    struct Step {
        QString label;
        std::function<Task<>()> undo, redo;
    };
    struct Progress {
        QString label;
        int done = 0, total = 1;
    };
    struct Info {
        FileEntry entry;
        QString type, permissions, target;
        QDateTime opened;
        qint64 size = -1, items = -1;
        QList<OpeningApp> apps;
        std::shared_ptr<std::atomic_bool> stop = std::make_shared<std::atomic_bool>(false);
    };

    void onShell();
    /// {title, icon, path} of places.
    [[nodiscard]] QVariantList rows(std::initializer_list<Place> places) const;
    /// `own`: also those that files are not taken from.
    [[nodiscard]] QVariantList locations(bool own) const;
    /// That of the file chooser too.
    [[nodiscard]] QList<FilesWindow *> allWindows() const;
    [[nodiscard]] Target target() const;
    bool perform(const QString &id, const Target &t);
    /// "Paste", "Paste Item" or "Paste 3 Items".
    [[nodiscard]] static QString pasteLabel(qsizetype n);
    void refresh();
    void select(const QString &dir, const QStringList &paths, bool rename = false);
    void checkTrash();
    Task<> findVolumes();
    void setVolumes();
    /// Nothing of ours is in this folder any more.
    void leave(const QString &folder);
    Task<> mountAndOpen(Volume v, QPointer<FilesWindow> window);
    Task<> unmount(Volume v);

    FileOps::OnConflict conflict(bool moving);
    /// Shows errors; with a progress panel if it takes more than a moment.
    Task<> run(QString label, int total, std::function<Task<>()> body);
    void push(Step s);
    Task<> stepBack(bool redo);

    Task<> openEntry(FileEntry e, QPointer<FilesWindow> from, FileList siblings);
    void openAll(const Target &t);
    void launch(const OpeningApp &app, const FileList &items);
    [[nodiscard]] QList<OpeningApp> appsForAll(const FileList &items);
    void openTerminal(const QString &dir);
    void showPreview(const FileList &items, qsizetype index = 0);
    void previewSelection(const Target &t);
    void followPreview();
    Task<> showInfo(QString path);

    void newItem(const QString &dir, bool folder);
    void moveToTrash(const QStringList &paths);
    void putBack(const FileList &items);
    Task<> deleteForever(FileList items);
    Task<> askAndEmptyTrash();
    void duplicate(const QStringList &paths);
    void createLink(const FileList &items);
    void compress(const QStringList &paths);
    void copyTo(const QStringList &paths, const QString &dir);
    void moveTo(const QStringList &paths, const QString &dir);
    void copyItems(const FileList &items, bool cut);
    void copyPaths(const FileList &items);
    [[nodiscard]] QStringList clipboard() const;
    void paste(const QString &dir, bool move = false);
    [[nodiscard]] QString counted(const QStringList &paths) const;
    void typeSelect(FilesWindow *window, const QString &letter);

    ShellController *m_shell;
    FileOps m_ops;
    Places m_places;
    DiskSource *m_disks;
    QList<Volume> m_found; ///< By the folders in which disks are mounted.
    OpenWith m_openWith;
    FilesWindow::Look m_look;
    std::unique_ptr<DesktopModel> m_desktop;

    std::map<int, std::unique_ptr<FilesWindow>> m_windows; ///< Those that are closing too.
    QString m_opening; ///< Where the window that is being made starts.
    int m_focusedWindow = -1;
    bool m_desktopActive = false;
    Target m_menu;

    std::deque<Dialog> m_dialogs;
    int m_asked = 0;
    bool m_applyToAll = false;
    FileList m_preview;
    qsizetype m_previewIndex = 0;
    std::optional<Info> m_info;
    std::shared_ptr<Progress> m_progress;
    QList<Step> m_undo, m_redo;
    QFileSystemWatcher m_watcher;
    bool m_trashFull = false;
    QString m_typed;
    QElapsedTimer m_typedAt;
    FileChooser m_chooser{*this}; ///< Last: it uses the rest.
};

} // namespace nexit
