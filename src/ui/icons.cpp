#include "icons.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImageReader>
#include <QPainter>
#include <QSvgRenderer>
#include <QUrl>

#include <array>

namespace nexit {

using namespace Qt::StringLiterals;

namespace {

QStringList themeDirs()
{
    const auto list = [](const char *name) { return qEnvironmentVariable(name).split(u':', Qt::SkipEmptyParts); };
    const QString home = QDir::homePath();
    QStringList data{qEnvironmentVariable("XDG_DATA_HOME")};
    if (data.first().isEmpty()) data = {home + "/.local/share"_L1};
    const QStringList system = list("XDG_DATA_DIRS");
    data += system.isEmpty() ? QStringList{u"/usr/local/share"_s, u"/usr/share"_s} : system;

    QStringList roots = list("KLARA_ICON_PATH");
    roots << home + "/.icons"_L1;
    for (const auto &d : std::as_const(data)) roots << d + "/icons"_L1;
    roots << u"/var/lib/flatpak/exports/share/icons"_s << home + "/.local/share/flatpak/exports/share/icons"_L1;

    const QString wanted = qEnvironmentVariable("KLARA_ICON_THEME");
    QStringList themes = wanted.isEmpty() ? QStringList{u"Papirus"_s, u"Papirus-Light"_s} : QStringList{wanted};
    themes << u"hicolor"_s << u"Adwaita"_s;
    QStringList out;
    for (const auto &theme : std::as_const(themes)) {
        for (const auto &root : std::as_const(roots)) {
            const QString dir = root + u'/' + theme;
            if (!out.contains(dir) && QFileInfo(dir).isDir()) out << dir;
        }
    }
    return out;
}

} // namespace

QString IconLookup::resolve(const QString &name)
{
    if (name.isEmpty()) return {};
    const QMutexLocker lock(&m_lock);
    QString wanted = name;
    if (name.startsWith(u'/')) {
        const QFileInfo file(name);
        // A format that cannot be read (old .xpm): the icon of that name.
        if (file.exists() && (QImageReader::supportedImageFormats().contains(file.suffix().toLower().toLatin1()) || file.suffix() == "svg"_L1))
            return name;
        wanted = file.completeBaseName();
    }
    const auto it = m_found.constFind(wanted);
    return it != m_found.cend() ? *it : *m_found.insert(wanted, find(wanted));
}

QString IconLookup::find(const QString &name)
{
    // Some desktop files name the file, which the specification forbids.
    if (name.endsWith(".png"_L1) || name.endsWith(".svg"_L1)) return find(name.chopped(4));
    if (const QString own = u":/icons/"_s + name + ".svg"_L1; QFile::exists(own)) return own;

    static constexpr std::array sizes{"scalable", "64x64", "48x48", "128x128", "256x256", "96x96", "72x72", "32x32", "512x512", "24x24"};
    static constexpr std::array contexts{"apps", "places", "mimetypes", "devices", "status", "actions", "categories", "emblems"};
    static constexpr std::array types{".svg", ".png"};
    if (!m_themes) m_themes = themeDirs();
    for (const auto &theme : std::as_const(*m_themes))
        for (const auto *size : sizes)
            for (const auto *context : contexts)
                for (const auto *type : types)
                    if (const QString p = theme + u'/' + QLatin1String(size) + u'/' + QLatin1String(context) + u'/' + name + QLatin1String(type); QFile::exists(p)) return p;
    for (const auto *type : types)
        if (const QString p = "/usr/share/pixmaps/"_L1 + name + QLatin1String(type); QFile::exists(p)) return p;
    return {};
}

QImage IconProvider::requestImage(const QString &id, QSize *size, const QSize &requested)
{
    const QSize want = requested.isValid() && !requested.isEmpty() ? requested : QSize(64, 64);
    QString path = m_lookup.resolve(QUrl::fromPercentEncoding(id.toUtf8()));
    if (path.isEmpty()) path = m_lookup.resolve(u"application-x-executable"_s);
    QImage out(want, QImage::Format_ARGB32_Premultiplied);
    out.fill(Qt::transparent);
    if (path.endsWith(".svg"_L1)) {
        QSvgRenderer svg(path);
        svg.setAspectRatioMode(Qt::KeepAspectRatio);
        QPainter p(&out);
        svg.render(&p, QRectF(QPointF(), want));
    } else {
        QImageReader reader(path);
        const QImage picture = reader.read();
        if (!picture.isNull()) {
            const QSize fit = picture.size().scaled(want, Qt::KeepAspectRatio);
            QPainter p(&out);
            p.drawImage(QPoint((want.width() - fit.width()) / 2, (want.height() - fit.height()) / 2),
                        picture.scaled(fit, Qt::IgnoreAspectRatio, Qt::SmoothTransformation));
        }
    }
    if (size) *size = want;
    return out;
}

} // namespace nexit
