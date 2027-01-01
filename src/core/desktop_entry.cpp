#include "desktop_entry.h"

#include <QFile>
#include <QDir>
#include <QLocale>
#include <QStandardPaths>
#include <QUrl>

namespace nexit {

using namespace Qt::StringLiterals;

namespace {

bool there(const QString &program) { return !QStandardPaths::findExecutable(program).isEmpty(); }

QStringList words(const QString &exec)
{
    QStringList out;
    QString word;
    bool quoted = false, any = false;
    const auto flush = [&] {
        if (any) out << word;
        word.clear();
        any = false;
    };
    for (qsizetype i = 0; i < exec.size(); ++i) {
        const QChar c = exec[i];
        if (!quoted && (c == u' ' || c == u'\t')) {
            flush();
            continue;
        }
        any = true;
        if (c == u'"') quoted = !quoted;
        else if (quoted && c == u'\\' && i + 1 < exec.size()) word += exec[++i];
        else word += c;
    }
    flush();
    return out;
}

bool isAddress(const QString &s)
{
    return s.startsWith("http://"_L1, Qt::CaseInsensitive) || s.startsWith("https://"_L1, Qt::CaseInsensitive) || s.startsWith("mailto:"_L1, Qt::CaseInsensitive);
}

} // namespace

DesktopEntry DesktopEntry::read(const QString &path)
{
    DesktopEntry out;
    out.path = path;
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly)) return out;
    bool inside = false;
    for (const auto &raw : QString::fromUtf8(f.read(1 << 20)).split(u'\n')) {
        const QString line = raw.trimmed();
        if (line.startsWith(u'[')) inside = line == "[Desktop Entry]"_L1;
        const auto eq = line.indexOf(u'=');
        if (!inside || line.startsWith(u'#') || eq < 1) continue;
        QString value;
        const auto text = QStringView(line).mid(eq + 1).trimmed();
        for (qsizetype i = 0; i < text.size(); ++i) {
            if (text[i] != u'\\' || i + 1 == text.size()) {
                value += text[i];
                continue;
            }
            switch (const QChar c = text[++i]; c.unicode()) {
            case u's': value += u' '; break;
            case u'n': value += u'\n'; break;
            case u't': value += u'\t'; break;
            case u'r': value += u'\r'; break;
            case u'\\': value += u'\\'; break;
            default: value += u'\\'; value += c;
            }
        }
        out.values.insert(line.left(eq).trimmed(), value);
    }
    return out;
}

QString DesktopEntry::text(const QString &key) const
{
    const QString locale = QLocale().name();
    for (const auto &name : {locale, locale.section(u'_', 0, 0)})
        if (const auto at = values.constFind(key + u'[' + name + u']'); at != values.cend()) return *at;
    return value(key);
}

bool DesktopEntry::runsHere() const
{
    const auto lists = [&](const QString &key) { return list(key).contains(u"Klara"_s); };
    if (values.contains(u"OnlyShowIn"_s) ? !lists(u"OnlyShowIn"_s) : lists(u"NotShowIn"_s)) return false;
    const QString probe = value(u"TryExec"_s);
    const QStringList exec = words(value(u"Exec"_s));
    return !exec.isEmpty() && there(probe.isEmpty() ? exec.first() : probe);
}

QList<QStringList> DesktopEntry::commands(const QStringList &files) const
{
    const QStringList args = words(value(u"Exec"_s));
    const auto named = [](const QString &code, const QString &file) {
        return code.endsWith(u'u', Qt::CaseInsensitive) && !isAddress(file) ? QString::fromUtf8(QUrl::fromLocalFile(file).toEncoded()) : file;
    };
    QList<QStringList> batches;
    if (files.size() > 1 && (args.contains("%f"_L1) || args.contains("%u"_L1)))
        for (const auto &f : files) batches << QStringList{f};
    else batches << files;

    QList<QStringList> out;
    for (const auto &batch : std::as_const(batches)) {
        QStringList argv;
        for (const auto &a : args) {
            if (a == "%f"_L1 || a == "%u"_L1) {
                if (!batch.isEmpty()) argv << named(a, batch.first());
            } else if (a == "%F"_L1 || a == "%U"_L1) {
                for (const auto &f : batch) argv << named(a, f);
            } else if (a == "%i"_L1) {
                if (const QString icon = value(u"Icon"_s); !icon.isEmpty()) argv << u"--icon"_s << icon;
            } else if (a == "%c"_L1) {
                argv << text(u"Name"_s);
            } else if (a == "%k"_L1) {
                argv << path;
            } else {
                // Inside of a word only %% means something.
                QString word;
                for (qsizetype i = 0; i < a.size(); ++i) {
                    if (a[i] != u'%' || i + 1 == a.size()) word += a[i];
                    else if (a[++i] == u'%') word += u'%';
                }
                if (!word.isEmpty() || a.isEmpty()) argv << word;
            }
        }
        if (!argv.isEmpty()) out << argv;
    }
    return out;
}

QStringList terminalProgram()
{
    const QStringList chosen = qEnvironmentVariable("KLARA_TERMINAL").split(u' ', Qt::SkipEmptyParts);
    if (!chosen.isEmpty()) return chosen;
    for (const auto &name : {u"skal"_s, u"x-terminal-emulator"_s})
        if (there(name)) return {name};
    return {};
}

QStringList terminalCommand()
{
    QStringList t = terminalProgram();
    if (!t.isEmpty() && t.first() == "x-terminal-emulator"_L1) t << u"-e"_s;
    return t;
}

QStringList dataDirs()
{
    const QString own = qEnvironmentVariable("XDG_DATA_HOME"), home = QDir::homePath();
    QStringList out{own.isEmpty() ? home + "/.local/share"_L1 : own};
    const QStringList system = qEnvironmentVariable("XDG_DATA_DIRS").split(u':', Qt::SkipEmptyParts);
    if (!system.isEmpty()) return out << system;
    // Sessions started without a full environment still find the last ones.
    return out << u"/usr/local/share"_s << u"/usr/share"_s << u"/var/lib/flatpak/exports/share"_s << home + "/.local/share/flatpak/exports/share"_L1
               << u"/var/lib/snapd/desktop"_s;
}

} // namespace nexit
