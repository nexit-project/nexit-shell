#pragma once

namespace nexit {

/// How many cells of a terminal a character takes: 0 for marks and controls,
/// 2 for Chinese, Japanese, Korean and emoji.
int charWidth(char32_t c);

} // namespace nexit
