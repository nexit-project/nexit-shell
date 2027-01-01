#include "places.h"

#include "file_ops.h"

#include <QFile>

#include <algorithm>
#include <array>

namespace nexit {

using namespace Qt::StringLiterals;

namespace {

struct Known {
    Place place;
    const char *label, *icon;
    const char *key; ///< In user-dirs.dirs; the label is the folder in the home otherwise.
};
constexpr std::array kKnown{
    Known{Place::Desktop, "Desktop", "user-desktop", "DESKTOP"},
    Known{Place::Home, "Home", "user-home", nullptr},
    Known{Place::Documents, "Documents", "folder-documents", "DOCUMENTS"},
    Known{Place::Downloads, "Downloads", "folder-download", "DOWNLOAD"},
    Known{Place::Pictures, "Pictures", "folder-pictures", "PICTURES"},
    Known{Place::Music, "Music", "folder-music", "MUSIC"},
    Known{Place::Videos, "Videos", "folder-videos", "VIDEOS"},
    Known{Place::Applications, "Applications", "folder", nullptr},
    Known{Place::Trash, "Trash", "user-trash", nullptr},
    Known{Place::Computer, "Computer", "drive-harddisk", nullptr},
};
const Known &known(Place p) { return *std::ranges::find(kKnown, p, &Known::place); }

} // namespace

Places::Places(QString trash, QString home, const QString &config) : m_home(std::move(home)), m_trash(std::move(trash))
{
    QFile f(config + u"/user-dirs.dirs"_s);
    if (!f.open(QIODevice::ReadOnly)) return;
    // XDG_DESKTOP_DIR="$HOME/Desktop"
    for (const auto &raw : QString::fromUtf8(f.readAll()).split(u'\n')) {
        const QString line = raw.trimmed();
        const auto eq = line.indexOf("_DIR=\""_L1);
        if (!line.startsWith("XDG_"_L1) || eq < 5 || !line.endsWith(u'"') || line.size() < eq + 7) continue;
        QString path = line.sliced(eq + 6).chopped(1);
        if (path.startsWith("$HOME"_L1)) path.replace(0, 5, m_home);
        while (path.size() > 1 && path.endsWith(u'/')) path.chop(1);
        m_userDirs.insert(line.sliced(4, eq - 4), path);
    }
}

QString Places::defaultConfig()
{
    const QString config = qEnvironmentVariable("XDG_CONFIG_HOME");
    return config.isEmpty() ? QDir::homePath() + u"/.config"_s : config;
}

QString Places::pathOf(Place p) const
{
    switch (p) {
    case Place::Home: return m_home;
    case Place::Trash: return m_trash;
    case Place::Computer: return u"/"_s;
    default: break;
    }
    const auto &k = known(p);
    // One that is not wanted is set to the home.
    const QString own = k.key ? m_userDirs.value(QLatin1String(k.key)) : QString();
    return own.isEmpty() || own == m_home ? m_home + u'/' + QLatin1String(k.label) : own;
}

std::optional<Place> Places::at(const QString &path) const
{
    for (const auto &k : kKnown)
        if (pathOf(k.place) == path) return k.place;
    return std::nullopt;
}

QString Places::titleOf(const QString &path) const
{
    if (const auto p = at(path)) return label(*p);
    const auto v = std::ranges::find(volumes, path, &Volume::path);
    return v != volumes.end() ? v->name : FileOps::nameOf(path);
}

QString Places::label(Place p) { return QLatin1String(known(p).label); }
QString Places::icon(Place p) { return QLatin1String(known(p).icon); }

void Places::ensure() const
{
    for (const auto p : {Place::Applications, Place::Desktop, Place::Documents, Place::Downloads, Place::Pictures, Place::Music, Place::Videos}) QDir().mkpath(pathOf(p));
}

QStringList Places::mountFolders() const
{
    const QString user = qEnvironmentVariable("USER", FileOps::nameOf(m_home));
    return {u"/media/"_s + user, u"/run/media/"_s + user, u"/media"_s, u"/mnt"_s};
}

QList<Volume> Places::findVolumes(const QStringList &mountFolders)
{
    QList<Volume> out;
    for (const auto &base : mountFolders) {
        for (const auto &info : QDir(base).entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::NoSymLinks)) {
            QString name = info.fileName();
            const QString path = info.filePath();
            if (mountFolders.contains(path) || name == "wsl"_L1 || name == "wslg"_L1) continue;
            // Only a mount point that has something in it.
            if (std::ranges::contains(out, path, &Volume::path) || QDir(path).isEmpty()) continue;
            if (base == "/mnt"_L1 && name.size() == 1) name = name.toUpper() + u':';
            out << Volume{name, path};
        }
    }
    return out;
}

} // namespace nexit
