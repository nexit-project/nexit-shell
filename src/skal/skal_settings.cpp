#include "skal_settings.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>

#include <algorithm>

namespace nexit {

using namespace Qt::StringLiterals;

const std::vector<SkalProfile> &SkalProfile::all()
{
    // Background, foreground, cursor, selection (with alpha), then the colours
    // black, red, green, yellow, blue, magenta, cyan, white and the bright ones.
    static const std::vector<SkalProfile> list{
        {u"Dark"_s, true, 0xff1e1e20, 0xfff2f2f4, 0xffa0a0a6, 0x66508cdc,
         {0xff3a3a3c, 0xffff453a, 0xff32d74b, 0xffffd60a, 0xff3d9bff, 0xffda7bff, 0xff5ac8f5, 0xffd1d1d6,
          0xff7c7c82, 0xffff7a71, 0xff6be37c, 0xffffe35c, 0xff76b8ff, 0xffe7a4ff, 0xff92ddfa, 0xffffffff}},
        {u"Light"_s, false, 0xffffffff, 0xff1d1d1f, 0xff7f7f85, 0x4d3d8bff,
         {0xff1d1d1f, 0xffc41a16, 0xff1f7a33, 0xff8a6100, 0xff0b5fd0, 0xff9a2fae, 0xff0b7285, 0xff8e8e93,
          0xff636366, 0xffe0362c, 0xff2a9a45, 0xffa87400, 0xff2f7bea, 0xffb54bc9, 0xff138ba0, 0xff48484a}},
        {u"Midnight"_s, true, 0xff000000, 0xfff5f5f7, 0xff5e9bff, 0x66508cdc,
         {0xff3a3a3c, 0xffff453a, 0xff32d74b, 0xffffd60a, 0xff3d9bff, 0xffda7bff, 0xff5ac8f5, 0xffd1d1d6,
          0xff7c7c82, 0xffff7a71, 0xff6be37c, 0xffffe35c, 0xff76b8ff, 0xffe7a4ff, 0xff92ddfa, 0xffffffff}},
        {u"Ocean"_s, true, 0xff0e2a47, 0xffe6f1fb, 0xff7fd4ff, 0x665aa9e6,
         {0xff27425e, 0xffff6b6b, 0xff7ee2a8, 0xffffd479, 0xff6cb6ff, 0xffc9a2ff, 0xff64dfdf, 0xffd6e6f5,
          0xff6c8ba8, 0xffff9494, 0xffa5f0c5, 0xffffe2a3, 0xff9dceff, 0xffdec4ff, 0xff9cf0f0, 0xffffffff}},
        {u"Phosphor"_s, true, 0xff07130b, 0xff4dff7c, 0xff4dff7c, 0x5533ff66,
         {0xff10301a, 0xffff6b5e, 0xff33ff66, 0xffd8ff5a, 0xff4fd3a0, 0xff9be870, 0xff5cffc0, 0xffb8ffc8,
          0xff3f8f57, 0xffff9a8f, 0xff7dff9c, 0xffe8ff96, 0xff86f0c6, 0xffc0fa9e, 0xff9cffda, 0xffe8ffee}},
        {u"Paper"_s, false, 0xfff6efdf, 0xff3b3228, 0xffa5713a, 0x4dd08a3c,
         {0xff3b3228, 0xffb23a2e, 0xff5b7b1e, 0xff9a6b00, 0xff2d6a94, 0xff8c4a79, 0xff2e7d73, 0xff9c8f7a,
          0xff7a6e5c, 0xffcf5446, 0xff73982d, 0xffb98410, 0xff4286b3, 0xffa8629a, 0xff43988d, 0xff54493a}},
    };
    return list;
}

const SkalProfile &SkalProfile::named(const QString &name)
{
    const auto it = std::ranges::find(all(), name, &SkalProfile::name);
    return it == all().end() ? all().front() : *it;
}

QRgb SkalProfile::palette(int n) const
{
    if (n < 16) return colors[std::size_t(n)];
    if (n >= 232) return qRgb(8 + (n - 232) * 10, 8 + (n - 232) * 10, 8 + (n - 232) * 10);
    const auto part = [](int v) { return v == 0 ? 0 : 55 + 40 * v; };
    n -= 16;
    return qRgb(part(n / 36), part(n / 6 % 6), part(n % 6));
}

QRgb SkalProfile::resolve(CellColor c, bool isBackground) const
{
    switch (c.kind) {
    case CellColor::Palette: return palette(c.r);
    case CellColor::Rgb: return qRgb(c.r, c.g, c.b);
    case CellColor::Normal: break;
    }
    return isBackground ? background : foreground;
}

SkalSettings::SkalSettings(QString file, QObject *parent) : QObject(parent), m_file(std::move(file)), m_profile(&SkalProfile::all().front())
{
    QFile f(m_file);
    if (m_file.isEmpty() || !f.open(QIODevice::ReadOnly)) return;
    const auto o = QJsonDocument::fromJson(f.readAll()).object();
    m_profile = &SkalProfile::named(o.value("profile"_L1).toString());
    m_fontSize = std::clamp(o.value("fontSize"_L1).toDouble(m_fontSize), kLeastFont, kMostFont);
    m_scrollback = std::clamp(o.value("scrollback"_L1).toInt(m_scrollback), 0, 100000);
    const QString cursor = o.value("cursor"_L1).toString();
    m_cursor = cursor == "verticalBar"_L1 ? Screen::CursorShape::Bar : cursor == "underline"_L1 ? Screen::CursorShape::Underline : Screen::CursorShape::Block;
}

void SkalSettings::save()
{
    emit changed();
    if (m_file.isEmpty()) return;
    QDir().mkpath(QFileInfo(m_file).path());
    const QString cursor = m_cursor == Screen::CursorShape::Bar ? u"verticalBar"_s : cursorName();
    QSaveFile f(m_file);
    const QJsonObject o{{u"profile"_s, m_profile->name}, {u"fontSize"_s, m_fontSize}, {u"cursor"_s, cursor}, {u"scrollback"_s, m_scrollback}};
    if (!f.open(QIODevice::WriteOnly) || f.write(QJsonDocument(o).toJson()) < 0 || !f.commit()) qWarning("Skal: the settings were not saved: %s", qPrintable(f.errorString()));
}

void SkalSettings::setProfile(const QString &name)
{
    m_profile = &SkalProfile::named(name);
    save();
}

void SkalSettings::setFontSize(double v)
{
    m_fontSize = std::clamp(v, kLeastFont, kMostFont);
    save();
}

QString SkalSettings::cursorName() const
{
    return m_cursor == Screen::CursorShape::Bar ? u"bar"_s : m_cursor == Screen::CursorShape::Underline ? u"underline"_s : u"block"_s;
}

void SkalSettings::setCursor(const QString &name)
{
    m_cursor = name == "bar"_L1 ? Screen::CursorShape::Bar : name == "underline"_L1 ? Screen::CursorShape::Underline : Screen::CursorShape::Block;
    save();
}

QVariantList SkalSettings::profiles()
{
    QVariantList out;
    for (const auto &p : SkalProfile::all()) {
        QVariantList colors;
        for (const auto c : p.colors) colors << QColor::fromRgb(c);
        out << QVariantMap{{u"name"_s, p.name}, {u"background"_s, QColor::fromRgb(p.background)}, {u"foreground"_s, QColor::fromRgb(p.foreground)},
                           {u"cursor"_s, QColor::fromRgb(p.cursor)}, {u"colors"_s, colors}};
    }
    return out;
}

} // namespace nexit
