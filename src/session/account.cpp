#include "account.h"

#include <QHash>
#include <QRegularExpression>

#include <algorithm>
#include <pwd.h>
#include <unistd.h>

namespace nexit {

using namespace Qt::StringLiterals;

QString Account::initials() const
{
    const auto words = realName.simplified().split(u' ', Qt::SkipEmptyParts);
    if (words.isEmpty()) return u"?"_s;
    const auto first = [](const QString &w) { return w.first(w.front().isHighSurrogate() && w.size() > 1 ? 2 : 1); };
    return (words.size() == 1 ? first(words.front()) : first(words.front()) + first(words.back())).toUpper();
}

QVariantMap Account::toVariant() const
{
    int sum = 0;
    for (const QChar c : userName) sum += c.unicode();
    return {{u"user"_s, userName}, {u"name"_s, realName}, {u"initials"_s, initials()}, {u"color"_s, sum % 6}};
}

Account Account::current()
{
    const auto *p = ::getpwuid(::getuid());
    if (!p) return {u"user"_s, u"User"_s};
    Account out{QString::fromLocal8Bit(p->pw_name), QString::fromUtf8(p->pw_gecos).section(u',', 0, 0).trimmed()};
    if (out.realName.isEmpty()) out.realName = out.userName;
    return out;
}

QString suggestUserName(const QString &realName)
{
    static const QHash<QChar, QString> latin{
        {u'а', u"a"_s}, {u'б', u"b"_s}, {u'в', u"v"_s}, {u'г', u"g"_s}, {u'д', u"d"_s}, {u'е', u"e"_s}, {u'ж', u"zh"_s}, {u'з', u"z"_s},
        {u'и', u"i"_s}, {u'й', u"y"_s}, {u'к', u"k"_s}, {u'л', u"l"_s}, {u'м', u"m"_s}, {u'н', u"n"_s}, {u'о', u"o"_s}, {u'п', u"p"_s},
        {u'р', u"r"_s}, {u'с', u"s"_s}, {u'т', u"t"_s}, {u'у', u"u"_s}, {u'ф', u"f"_s}, {u'х', u"h"_s}, {u'ц', u"ts"_s}, {u'ч', u"ch"_s},
        {u'ш', u"sh"_s}, {u'щ', u"sht"_s}, {u'ъ', u"a"_s}, {u'ь', u"y"_s}, {u'ю', u"yu"_s}, {u'я', u"ya"_s}};
    QString out;
    for (const QChar c : realName.toLower().normalized(QString::NormalizationForm_C)) {
        // Without the mark above it: é is e.
        const QChar plain = latin.contains(c) ? c : QString(c).normalized(QString::NormalizationForm_D).front();
        if ((plain >= u'a' && plain <= u'z') || (!out.isEmpty() && plain >= u'0' && plain <= u'9')) out += plain;
        else out += latin.value(c);
    }
    return out.left(32);
}

std::optional<QString> problemWithUserName(const QString &name)
{
    static const QRegularExpression good(u"^[a-z][a-z0-9_-]{0,31}\\z"_s);
    if (name.isEmpty()) return u"Type an account name."_s;
    if (!good.match(name).hasMatch()) return u"An account name has small Latin letters and digits only, and starts with a letter."_s;
    return std::nullopt;
}

} // namespace nexit
