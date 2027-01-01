#include "match.h"

#include <QStringList>

#include <algorithm>

namespace nexit {

int matchRank(const QString &name, const QString &query)
{
    static const QString separators = QStringLiteral(" \t-_.");
    const auto first = name.indexOf(query);
    if (first == 0) return 0;
    for (auto i = first; i > 0; i = name.indexOf(query, i + 1))
        if (separators.contains(name[i - 1])) return 1;
    if (first > 0) return 2;
    if (!query.contains(u' ')) return kNoMatch;
    return std::ranges::all_of(query.split(u' '), [&](const QString &w) { return name.contains(w); }) ? 2 : kNoMatch;
}

} // namespace nexit
