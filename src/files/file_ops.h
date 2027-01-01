#pragma once

#include "task.h"

#include <QDateTime>
#include <QList>
#include <QObject>
#include <QString>
#include <QStringList>

#include <functional>

namespace nexit {

/// A file operation that failed, in words for an alert.
struct FileError {
    QString message;
};

/// When the destination already holds something of that name.
enum class Conflict { Replace, KeepBoth, Skip, Stop };

struct ConflictAnswer {
    Conflict choice = Conflict::KeepBoth;
    bool applyToAll = false;
};

struct Transfer {
    QString from, to;
};

/// Something in the freedesktop Trash.
struct TrashRecord {
    QString original; ///< Where it lived.
    QString trashed;  ///< <trash>/files/<name>
    QString info;     ///< <trash>/info/<name>.trashinfo
};

/// Changes files the way a desktop does: names of copies, "Keep Both", the
/// Trash of freedesktop.org, which other file managers share. The slow parts
/// run on other threads. Errors are thrown as `FileError`.
class FileOps : public QObject {
    Q_OBJECT

public:
    using OnConflict = std::function<Task<ConflictAnswer>(const QString &name, bool isDir)>;
    using OnProgress = std::function<void(int done)>;

    explicit FileOps(QString trashDir = defaultTrash(), QObject *parent = nullptr);

    [[nodiscard]] QString trashFiles() const { return m_trash + QStringLiteral("/files"); }
    [[nodiscard]] QString trashInfo() const { return m_trash + QStringLiteral("/info"); }
    [[nodiscard]] bool inTrash(const QString &path) const { return path == trashFiles() || path.startsWith(trashFiles() + u'/'); }
    [[nodiscard]] bool trashIsEmpty() const;
    static QString defaultTrash();

    // Names
    static QString nameOf(const QString &path);
    static QString parentOf(const QString &path);
    static QString join(const QString &dir, const QString &name);
    /// "photo.final.jpg": "photo.final" and ".jpg". Folders have none.
    static std::pair<QString, QString> splitExtension(const QString &name, bool isDir = false);
    /// A free name: "name 2.ext", or for a copy "name copy.ext", "name copy 2.ext".
    static QString uniqueName(const QString &dir, const QString &name, bool isDir = false, bool copy = false);
    /// What is wrong with a name somebody typed; empty: nothing.
    static QString nameProblem(const QString &name);
    static bool exists(const QString &path);
    static bool isFolder(const QString &path); ///< A link to one is not.

    QString newFolder(const QString &dir, const QString &name = QStringLiteral("untitled folder"));
    QString newFile(const QString &dir, const QString &name = QStringLiteral("untitled.txt"));
    QString rename(const QString &path, const QString &name);
    QString link(const QString &target, const QString &at);

    Task<QList<Transfer>> copy(QStringList sources, QString dir, OnConflict ask = {}, OnProgress progress = {});
    Task<QList<Transfer>> move(QStringList sources, QString dir, OnConflict ask = {}, OnProgress progress = {});
    /// "name copy" beside each.
    Task<QList<Transfer>> duplicate(QStringList sources);

    Task<QList<TrashRecord>> trash(QStringList paths);
    [[nodiscard]] std::optional<TrashRecord> recordOf(const QString &trashed) const;
    /// Back to where they came from; a clash keeps both.
    Task<QList<Transfer>> putBack(QList<TrashRecord> records);
    Task<> deleteForever(QStringList paths);
    Task<> emptyTrash();

    static bool isArchive(const QString &name);
    Task<QString> compress(QStringList paths);
    /// Into a folder of its name beside it, or the only folder in it.
    Task<QString> extract(QString archive);

private:
    Task<QList<Transfer>> transfer(QStringList sources, QString dir, bool move, OnConflict ask, OnProgress progress);

    QString m_trash;
};

} // namespace nexit
