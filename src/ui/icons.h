#pragma once

#include <QHash>
#include <QMutex>
#include <QQuickImageProvider>

namespace nexit {

/// Finds freedesktop icon names. The bundled ones win (Klara is designed with
/// them); any other name is looked up in the installed themes, then in
/// /usr/share/pixmaps. An absolute path is used as it is.
class IconLookup {
public:
    /// Empty if there is none.
    [[nodiscard]] QString resolve(const QString &name);

private:
    [[nodiscard]] QString find(const QString &name);

    QMutex m_lock; ///< Pictures are loaded on other threads.
    QHash<QString, QString> m_found;
    std::optional<QStringList> m_themes;
};

/// image://icon/<name>
class IconProvider : public QQuickImageProvider {
public:
    IconProvider() : QQuickImageProvider(Image) {}
    QImage requestImage(const QString &id, QSize *size, const QSize &requested) override;

private:
    IconLookup m_lookup;
};

} // namespace nexit
