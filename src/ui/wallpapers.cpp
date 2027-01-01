#include "wallpapers.h"

#include <QDir>
#include <QFile>
#include <QImageReader>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMap>
#include <QRegularExpression>
#include <QSaveFile>

#include <algorithm>
#include <utility>

namespace nexit {

using namespace Qt::StringLiterals;

namespace {

constexpr auto kFirst = "matthias-schroder-64aCN1BEV-M-unsplash.jpg"_L1;

QJsonObject readObject(const QString &file)
{
    QFile f(file);
    return f.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(f.readAll()).object() : QJsonObject();
}

} // namespace

Wallpapers::Wallpapers(const QStringList &folders, QString config, QObject *parent)
    : QObject(parent), m_config(std::move(config)), m_chosen(readObject(m_config)["wallpaper"_L1].toString())
{
    QMap<QString, QString> files; // in order of their names
    for (const auto &dir : folders)
        for (const auto &f : QDir(dir).entryInfoList({u"*.jpg"_s, u"*.jpeg"_s, u"*.png"_s, u"*.webp"_s}, QDir::Files))
            if (!files.contains(f.fileName())) files.insert(f.fileName(), f.absoluteFilePath());
    QHash<QString, int> count;
    for (const auto &[id, path] : files.asKeyValueRange()) {
        const QString name = nameOf(id);
        const int n = ++count[name];
        m_choices.push_back({id, n == 1 ? name : u"%1 %2"_s.arg(name).arg(n), path});
    }
    if (m_chosen.startsWith(u'/')) addOwn(m_chosen);
    measure();
}

const WallpaperChoice *Wallpapers::current() const
{
    for (const QString &id : {m_chosen, QString(kFirst)})
        if (const auto it = std::ranges::find(m_choices, id, &WallpaperChoice::id); it != m_choices.end()) return &*it;
    return m_choices.empty() ? nullptr : &m_choices.front();
}

/// Only the last picture of the user is kept.
void Wallpapers::addOwn(const QString &path)
{
    if (!QImageReader(path).canRead()) return;
    std::erase_if(m_choices, [](const WallpaperChoice &c) { return c.id.startsWith(u'/'); });
    m_choices.push_back({path, nameOf(path.sliced(path.lastIndexOf(u'/') + 1)), path});
}

void Wallpapers::choose(const QString &id)
{
    if (id.startsWith(u'/')) addOwn(id);
    if (id == m_chosen || !std::ranges::contains(m_choices, id, &WallpaperChoice::id)) return;
    m_chosen = id;
    auto json = readObject(m_config);
    json["wallpaper"_L1] = id;
    QDir().mkpath(QFileInfo(m_config).path());
    QSaveFile f(m_config);
    if (!f.open(QIODevice::WriteOnly) || f.write(QJsonDocument(json).toJson()) < 0 || !f.commit()) qWarning("[Wallpaper] %s: %s", qPrintable(m_config), qPrintable(f.errorString()));
    measure();
    emit changed();
}

QString Wallpapers::nameOf(const QString &file)
{
    static const QRegularExpression by(u"^(.+)-[A-Za-z0-9_-]{11}-unsplash$"_s), gaps(u"[-_ ]+"_s);
    QString base = file.left(file.lastIndexOf(u'.'));
    if (const auto m = by.match(base); m.hasMatch()) base = m.captured(1);
    QStringList words = base.split(gaps, Qt::SkipEmptyParts);
    for (auto &w : words) w[0] = w[0].toUpper();
    return words.join(u' ');
}

bool Wallpapers::isDarkAbove(const QImage &picture)
{
    if (picture.isNull()) return true;
    const int w = picture.width(), h = picture.height();
    const int from = std::clamp(static_cast<int>((h - w / 1.6) / 2), 0, h - 1), to = std::min(from + 3, h);
    qint64 sum = 0;
    for (int y = from; y < to; ++y)
        for (int x = 0; x < w; ++x) sum += qGray(picture.pixel(x, y));
    return sum <= 150LL * (to - from) * w;
}

void Wallpapers::measure()
{
    const auto *c = current();
    QImageReader reader(c ? c->file : QString());
    if (const QSize s = reader.size(); s.isValid()) reader.setScaledSize(s.scaled(64, 64 * 64, Qt::KeepAspectRatio));
    m_dark = isDarkAbove(reader.read());
}

} // namespace nexit
