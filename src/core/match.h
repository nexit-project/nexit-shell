#pragma once

#include <QString>

namespace nexit {

inline constexpr int kNoMatch = 9;

/// How well `name` fits `query`, both in lower case: 0 it starts with the
/// query, 1 one of its words does, 2 it is somewhere inside, or all its words
/// are.
[[nodiscard]] int matchRank(const QString &name, const QString &query);

} // namespace nexit
