#pragma once

#include <QImage>
#include <QObject>
#include <QStringList>

#include <vector>

namespace nexit {

struct WallpaperChoice {
    QString id; ///< The name of the file: the same wherever Klara is installed. The whole path of a picture of the user.
    QString name, file;
};

/// The wallpapers there are, and the chosen one.
class Wallpapers : public QObject {
    Q_OBJECT

public:
    /// `config` remembers the choice (~/.config/klara/appearance.json).
    Wallpapers(const QStringList &folders, QString config, QObject *parent = nullptr);

    [[nodiscard]] const std::vector<WallpaperChoice> &choices() const { return m_choices; }
    /// Another one if the chosen file is gone; null if there are none.
    [[nodiscard]] const WallpaperChoice *current() const;
    /// Under the Pane it is dark, which takes white text.
    [[nodiscard]] bool darkAbove() const { return m_dark; }
    /// By its id, or the path of any picture.
    void choose(const QString &id);

    /// daniel-sessler-C6l894Q7wpI-unsplash.jpg: Daniel Sessler
    static QString nameOf(const QString &file);
    /// Whether the upper edge is, of what a 16:10 screen shows.
    static bool isDarkAbove(const QImage &picture);

signals:
    void changed();

private:
    void addOwn(const QString &path);
    void measure();

    QString m_config, m_chosen;
    std::vector<WallpaperChoice> m_choices;
    bool m_dark = true;
};

} // namespace nexit
