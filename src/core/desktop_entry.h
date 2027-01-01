#pragma once

#include <QHash>
#include <QString>
#include <QStringList>

namespace nexit {

/// The [Desktop Entry] group of a .desktop file, its escapes resolved.
struct DesktopEntry {
    QHash<QString, QString> values;
    QString path;

    static DesktopEntry read(const QString &path);

    [[nodiscard]] QString value(const QString &key) const { return values.value(key); }
    /// In the language of the user, if there is one.
    [[nodiscard]] QString text(const QString &key) const;
    [[nodiscard]] QStringList list(const QString &key) const { return value(key).split(u';', Qt::SkipEmptyParts); }
    [[nodiscard]] bool yes(const QString &key) const { return value(key) == QLatin1String("true"); }
    /// It is meant for this desktop and its program is there.
    [[nodiscard]] bool runsHere() const;

    /// `Exec=` as arguments for `files`, one list for each process: a program
    /// that takes one file is started once for each. Files may be web addresses.
    [[nodiscard]] QList<QStringList> commands(const QStringList &files = {}) const;
};

/// What a program with Terminal=true is started with; empty if there is none.
/// KLARA_TERMINAL has the choice of the user.
QStringList terminalCommand();
/// The same, for a terminal alone.
QStringList terminalProgram();

/// The folders with `applications`, the user's own first.
QStringList dataDirs();

} // namespace nexit
