#pragma once

#include "core/desktop_entry.h"

#include <QFileSystemWatcher>
#include <QMimeDatabase>
#include <QObject>

#include <functional>
#include <vector>

namespace nexit {

/// An installed program that can open files.
struct OpeningApp {
    QString id; ///< With `.desktop`, as in mimeapps.list.
    QString name, icon;
    QStringList types;
    DesktopEntry entry;

    bool operator==(const OpeningApp &o) const { return id == o.id; }
};

/// Which programs open which files: MimeType= of the .desktop files and
/// mimeapps.list, like in any freedesktop environment.
class OpenWith : public QObject {
    Q_OBJECT

public:
    /// Starts a program in a folder; false if that is not possible.
    using Start = std::function<bool(const QStringList &argv, const QString &dir)>;

    OpenWith(QString config, QStringList dataDirs, Start start, QObject *parent = nullptr);

    [[nodiscard]] QString typeOf(const QString &path, bool isDir = false) const;
    /// Best first: the choice of the user, then what fits the type most.
    QList<OpeningApp> appsFor(const QString &type);
    void setDefault(const QString &type, const QString &appId);
    /// False if it did not start.
    bool open(const OpeningApp &app, const QStringList &files) const;

private:
    void load();
    void readChoices(const QString &file);
    /// `type` and what it is a kind of: text/x-python is text/plain too.
    [[nodiscard]] QStringList lineage(const QString &type) const;
    [[nodiscard]] const OpeningApp *byId(const QString &id) const;

    QString m_config;
    QStringList m_dataDirs;
    Start m_start;
    QMimeDatabase m_types;
    QFileSystemWatcher m_watcher;
    bool m_loaded = false; ///< Read when first needed: it touches many files.
    std::vector<OpeningApp> m_apps;
    QHash<QString, QStringList> m_defaults, m_added, m_removed;
};

} // namespace nexit
