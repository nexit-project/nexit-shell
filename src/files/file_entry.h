#pragma once

#include <QDateTime>
#include <QList>
#include <QObject>
#include <QUrl>

#include <optional>

namespace nexit {

/// Broad kind of a file, for icons, Preview and the Kind column.
enum class FileKind { Folder, Image, Text, Code, Pdf, Audio, Video, Archive, Document, Spreadsheet, Presentation, Executable, AppImage, Other };

enum class FileSort { Name, Modified, Size, Kind };

class FileEntry {
    Q_GADGET
    Q_PROPERTY(QString path MEMBER path)
    Q_PROPERTY(QString name MEMBER name)
    Q_PROPERTY(QString displayName READ displayName)
    Q_PROPERTY(bool isDir MEMBER isDir)
    Q_PROPERTY(bool isLink MEMBER isLink)
    Q_PROPERTY(QString iconName READ iconName)
    Q_PROPERTY(QString kindText READ kindText)
    Q_PROPERTY(QString sizeText READ sizeText)
    Q_PROPERTY(QString dateText READ dateText)
    Q_PROPERTY(bool isImage READ isImage)
    Q_PROPERTY(bool isText READ isText)
    Q_PROPERTY(double size READ sizeNumber)
    Q_PROPERTY(QString stem READ stem) ///< What a rename selects: without the extension.
    /// With the time of the last change, so that an old picture is not reused.
    Q_PROPERTY(QUrl picture READ picture)

public:
    QString path, name;
    bool isDir = false;
    qint64 size = 0;
    QDateTime modified;
    QString label; ///< Shown instead of `name`, e.g. the name of an app for a .desktop file.
    QString icon;  ///< Instead of the icon of its kind.
    bool isLink = false;
    bool executable = false;

    bool operator==(const FileEntry &) const = default;

    [[nodiscard]] const QString &displayName() const { return label.isEmpty() ? name : label; }
    [[nodiscard]] QString extension() const;
    [[nodiscard]] FileKind kind() const;
    [[nodiscard]] QString iconName() const;
    [[nodiscard]] QString kindText() const;
    [[nodiscard]] QString sizeText() const;
    [[nodiscard]] QString dateText() const;
    [[nodiscard]] bool isImage() const { return kind() == FileKind::Image; }
    [[nodiscard]] bool isText() const { return kind() == FileKind::Text || kind() == FileKind::Code; }
    [[nodiscard]] double sizeNumber() const { return static_cast<double>(size); }
    [[nodiscard]] QString stem() const;
    [[nodiscard]] QUrl picture() const;
};

using FileList = QList<FileEntry>;

/// "file 2" before "file 10", and upper case like lower.
int naturalCompare(const QString &a, const QString &b);
FileList sorted(const FileList &list, FileSort by, bool ascending = true);

/// What is in a folder; nothing if it cannot be read. For another thread.
FileList listFolder(const QString &path, bool hidden = false);
std::optional<FileEntry> entryAt(const QString &path);

QString formatSize(qint64 bytes);
/// "Today at 14:05", "12 Mar 2026 at 09:30".
QString formatDate(const QDateTime &d, const QDateTime &now = QDateTime::currentDateTime());

} // namespace nexit
