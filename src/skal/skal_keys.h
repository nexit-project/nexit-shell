#pragma once

#include "screen.h"

#include <QKeyEvent>

namespace nexit {

/// The ASCII character a key stands for in shortcuts: that of the layout, or
/// where the layout has another script (Cyrillic, Greek) the one that a US
/// keyboard has there, so Ctrl+C is the same key in every layout. 0: none.
char shortcutKey(const QKeyEvent &e);

/// The menu action of a shortcut: Ctrl+Shift as in other terminals (what runs
/// inside never gets those), or Super. Empty: none.
QString skalShortcut(const QKeyEvent &e);

bool isModifier(int key);

/// What a key sends to the program; empty: nothing.
QByteArray keyBytes(const QKeyEvent &e, const Screen &screen);

} // namespace nexit
