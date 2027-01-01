#pragma once

#include "files_window.h"
#include "task.h"

#include <QKeyEvent>
#include <QMimeDatabase>
#include <QRegularExpression>

#include <deque>
#include <memory>
#include <optional>

namespace nexit {

class FilesService;

/// "Images": names by pattern (`*.png`) and kinds by MIME type (`image/*`).
struct FileFilter {
    QString name;
    QStringList globs, types;

    /// Upper case is the same as lower: a camera's IMG.JPG is a picture too.
    [[nodiscard]] bool matches(const QString &fileName) const;
};

/// A question of the program itself below the files ("Encoding"). Without
/// options it is a check box and its value "true" or "false".
struct ChooserChoice {
    QString id, label;
    QList<std::pair<QString, QString>> options; ///< Id and label.
    QString value;                              ///< At first.
};

/// What a program asks.
struct ChooserRequest {
    enum Kind { OpenFile, OpenFolder, SaveFile, SaveFiles };

    Kind kind = OpenFile;
    QString appId;  ///< Who asks; empty: unknown.
    QString title;  ///< Empty: the usual one.
    QString accept; ///< On the button that ends it; empty: the usual one.
    bool multiple = false;
    QList<FileFilter> filters;
    int filter = 0; ///< The first one shown.
    QList<ChooserChoice> choices;
    QString folder;    ///< Where to begin.
    QString name;      ///< To save one file.
    QStringList names; ///< To save many; only the folder is asked.
};

struct ChooserResult {
    QStringList paths;
    int filter = -1;
    QHash<QString, QString> choices;
};

/// One question: the folder shown, and what is chosen so far.
class ChooserSession : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("made by Klara Files")
    Q_PROPERTY(nexit::FilesWindow *files READ files CONSTANT)
    Q_PROPERTY(QString title READ title CONSTANT)
    Q_PROPERTY(QString appId READ appId CONSTANT)
    Q_PROPERTY(int stemLength READ stemLength CONSTANT) ///< Of the name at first, without the extension.
    Q_PROPERTY(QString acceptLabel READ acceptLabel CONSTANT)
    Q_PROPERTY(bool canAccept READ canAccept NOTIFY changed)
    Q_PROPERTY(bool saving READ saving CONSTANT)          ///< The name is asked too.
    Q_PROPERTY(bool wantsFolder READ wantsFolder CONSTANT)
    Q_PROPERTY(bool makesFolders READ makesFolders CONSTANT)
    Q_PROPERTY(QString name MEMBER m_name NOTIFY changed) ///< Of the file to save.
    Q_PROPERTY(QStringList filters READ filters CONSTANT)
    Q_PROPERTY(int filter READ filter WRITE setFilter NOTIFY changed) ///< -1: there are none.
    Q_PROPERTY(QVariantList choices READ choices NOTIFY changed)      ///< {id, label, options: [{id, label}], value}
    Q_PROPERTY(QVariantList ways READ ways NOTIFY changed)            ///< The way up: {path, title}, from here.

public:
    ChooserSession(FilesService &service, ChooserRequest request, const QString &folder, const FilesWindow::Look &look);

    [[nodiscard]] FilesWindow *files() { return &m_files; }
    [[nodiscard]] QString title() const;
    [[nodiscard]] QString appId() const { return m_request.appId; }
    [[nodiscard]] int stemLength() const;
    [[nodiscard]] QString acceptLabel() const;
    [[nodiscard]] bool canAccept() const;
    [[nodiscard]] bool saving() const { return m_request.kind == ChooserRequest::SaveFile; }
    [[nodiscard]] bool wantsFolder() const { return m_request.kind == ChooserRequest::OpenFolder || m_request.kind == ChooserRequest::SaveFiles; }
    [[nodiscard]] bool makesFolders() const { return m_request.kind != ChooserRequest::OpenFile; }
    [[nodiscard]] QStringList filters() const;
    [[nodiscard]] int filter() const { return m_filter; }
    void setFilter(int i);
    [[nodiscard]] QVariantList choices() const;
    [[nodiscard]] QVariantList ways() const;
    Q_INVOKABLE void setChoice(const QString &id, const QString &value);

    /// Two clicks, or Return on a folder.
    void open(const FileEntry &e);
    /// Return: into a folder first, unless a folder is what is wanted.
    void enter();
    Q_INVOKABLE void accept();
    Q_INVOKABLE void newFolder();
    Q_INVOKABLE void cancel() { finish(std::nullopt); }
    bool handleKey(const QKeyEvent &event);

    /// Nothing if the person, or the program, takes it back.
    [[nodiscard]] Answer<std::optional<ChooserResult>> answer() const { return m_answer; }
    [[nodiscard]] const ChooserRequest &request() const { return m_request; }

signals:
    void changed();
    void finished();

private:
    void finish(std::optional<ChooserResult> result);
    void finish(const QStringList &paths);
    [[nodiscard]] bool shows(const FileEntry &e);
    Task<> save();

    FilesService &m_service;
    const ChooserRequest m_request;
    FilesWindow m_files;
    QMimeDatabase m_types;
    QHash<QString, bool> m_fits; ///< By name, for the filter of now.
    QString m_name;
    int m_filter;
    QHash<QString, QString> m_values; ///< Of the choices.
    bool m_asking = false, m_finished = false;
    Answer<std::optional<ChooserResult>> m_answer;
};

/// Asks the person for files on behalf of programs, one question at a time.
class FileChooser : public QObject {
    Q_OBJECT

public:
    explicit FileChooser(FilesService &service) : m_service(service) {}
    ~FileChooser() override;

    [[nodiscard]] ChooserSession *current() const { return m_queue.empty() ? nullptr : m_queue.front().get(); }
    /// The session is there until it is answered.
    ChooserSession *choose(const ChooserRequest &request, const FilesWindow::Look &look);

signals:
    void currentChanged();

private:
    void end(ChooserSession *session);

    FilesService &m_service;
    std::deque<std::unique_ptr<ChooserSession>> m_queue;
    QHash<QString, QString> m_last; ///< Where each program was.
};

} // namespace nexit
