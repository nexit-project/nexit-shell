#pragma once

#include <QDir>
#include <QHash>
#include <QList>
#include <QString>

#include <optional>

namespace nexit {

enum class Place { Desktop, Home, Documents, Downloads, Pictures, Music, Videos, Applications, Trash, Computer };

/// A disk or another place that is mounted.
struct Volume {
    QString name, path;
    bool operator==(const Volume &) const = default;
};

/// The folders everybody has, where freedesktop (xdg-user-dirs) puts them.
class Places {
public:
    /// `config` is the folder with user-dirs.dirs.
    explicit Places(QString trash, QString home = QDir::homePath(), const QString &config = defaultConfig());

    static QString defaultConfig();

    [[nodiscard]] QString pathOf(Place p) const;
    [[nodiscard]] std::optional<Place> at(const QString &path) const;
    /// What to call a folder: "Documents", "Trash", the name of a disk.
    [[nodiscard]] QString titleOf(const QString &path) const;
    static QString label(Place p);
    static QString icon(Place p);
    /// Makes those that are missing.
    void ensure() const;

    QList<Volume> volumes;
    /// Folders in which disks get mounted.
    [[nodiscard]] QStringList mountFolders() const;
    /// Looks for them; for another thread.
    static QList<Volume> findVolumes(const QStringList &mountFolders);

private:
    QString m_home, m_trash;
    QHash<QString, QString> m_userDirs;
};

} // namespace nexit
