#pragma once

#include "core/shell_controller.h"

#include <QDir>
#include <QElapsedTimer>
#include <QQmlEngine>
#include <QVariantMap>

#include <chrono>
#include <functional>
#include <vector>

namespace nexit {

/// The names of the files below a folder, read on another thread so that the
/// desktop keeps drawing.
class FileIndex : public QObject {
    Q_OBJECT

public:
    struct Found {
        QString path, name;
        QString lower; ///< The name in lower case.
        bool isDir = false;
    };
    static constexpr int kMost = 100'000;

    explicit FileIndex(QString root, QObject *parent = nullptr) : QObject(parent), m_root(std::move(root)) {}

    [[nodiscard]] const QString &root() const { return m_root; }
    /// Nothing is known yet.
    [[nodiscard]] bool loading() const { return m_reading && !m_known; }
    /// Reads the names again if they are old; until then the old ones serve.
    void refresh();
    /// The best ones for a query in lower case.
    [[nodiscard]] std::vector<Found> search(const QString &query, int most) const;

    /// Folder by folder from the top, so what is near comes first and the limit
    /// cuts off what is deep. Links are not followed.
    static std::vector<Found> read(const QString &root, int most = kMost);

    std::chrono::milliseconds maxAge{60'000};

signals:
    void changed();

private:
    QString m_root;
    std::vector<Found> m_files;
    QElapsedTimer m_age;
    bool m_reading = false, m_known = false;
};

/// Finds apps, settings and files, and opens them.
class Search : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool open READ isOpen NOTIFY openChanged)
    Q_PROPERTY(bool loading READ loading NOTIFY filesChanged) ///< Files are not known yet.

public:
    struct Setting {
        QString id, label, icon, keywords;
    };

    explicit Search(ShellController *shell, const QString &root = QDir::homePath(), QObject *parent = nullptr);
    ~Search() override;

    /// The one that `main` made.
    static Search *create(QQmlEngine *, QJSEngine *);

    [[nodiscard]] bool isOpen() const { return m_open; }
    [[nodiscard]] bool loading() const { return m_files.loading(); }
    void show();
    Q_INVOKABLE void close();
    /// {group, kind, id, icon, name, where}, those of a group together.
    Q_INVOKABLE [[nodiscard]] QVariantList find(const QString &query) const;
    /// Opens it, or shows a file in its folder.
    Q_INVOKABLE void choose(const QVariantMap &item, bool reveal = false);

    /// What can be found besides apps and files.
    std::vector<Setting> settings;
    std::function<void(const QString &id)> onSetting;
    std::function<void(const QString &path, bool reveal)> onFile;

signals:
    void openChanged();
    void filesChanged();

private:
    ShellController *m_shell;
    FileIndex m_files;
    bool m_open = false;
};

} // namespace nexit
