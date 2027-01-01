#pragma once

#include "screen.h"

#include <QtQmlIntegration/qqmlintegration.h>
#include <QColor>
#include <QObject>
#include <QVariantList>

#include <array>
#include <vector>

namespace nexit {

/// A look for the terminal.
struct SkalProfile {
    QString name;
    bool dark;
    QRgb background, foreground, cursor, selection;
    std::array<QRgb, 16> colors;

    /// One of the 256 colours that programs name by number.
    [[nodiscard]] QRgb palette(int n) const;
    /// What a cell asks for.
    [[nodiscard]] QRgb resolve(CellColor c, bool background) const;

    static const std::vector<SkalProfile> &all();
    /// The first one if there is none of this name.
    static const SkalProfile &named(const QString &name);
};

/// What the person chose for Skal; kept in a file.
class SkalSettings : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("")
    Q_PROPERTY(QString profile READ profileName WRITE setProfile NOTIFY changed)
    Q_PROPERTY(QVariantList profiles READ profiles CONSTANT) ///< {name, background, foreground, cursor, colors}
    Q_PROPERTY(bool dark READ dark NOTIFY changed)
    Q_PROPERTY(QColor background READ background NOTIFY changed)
    Q_PROPERTY(double fontSize MEMBER m_fontSize WRITE setFontSize NOTIFY changed)
    Q_PROPERTY(QString cursor READ cursorName WRITE setCursor NOTIFY changed) ///< block, bar or underline.
    Q_PROPERTY(double leastFont MEMBER kLeastFont CONSTANT)
    Q_PROPERTY(double mostFont MEMBER kMostFont CONSTANT)

public:
    static constexpr double kLeastFont = 8, kMostFont = 40;

    explicit SkalSettings(QString file = {}, QObject *parent = nullptr);

    [[nodiscard]] const SkalProfile &profile() const { return *m_profile; }
    [[nodiscard]] QString profileName() const { return m_profile->name; }
    void setProfile(const QString &name);
    [[nodiscard]] bool dark() const { return m_profile->dark; }
    [[nodiscard]] QColor background() const { return QColor::fromRgb(m_profile->background); }
    [[nodiscard]] double fontSize() const { return m_fontSize; }
    void setFontSize(double v);
    /// Until a program asks for another shape.
    [[nodiscard]] Screen::CursorShape cursor() const { return m_cursor; }
    [[nodiscard]] QString cursorName() const;
    void setCursor(const QString &name);
    /// Lines kept above the screen, for terminals opened from now on.
    [[nodiscard]] int scrollback() const { return m_scrollback; }
    [[nodiscard]] static QVariantList profiles();

signals:
    void changed();

private:
    void save();

    QString m_file;
    const SkalProfile *m_profile;
    double m_fontSize = 13;
    Screen::CursorShape m_cursor = Screen::CursorShape::Block;
    int m_scrollback = 10000;
};

} // namespace nexit
