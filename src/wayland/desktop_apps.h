#pragma once

#include "core/app_entry.h"

namespace nexit {

/// The installed programs (.desktop files) that want to be seen here.
std::vector<AppEntry> installedApps();

/// Klara's own apps, then the installed programs.
std::vector<AppEntry> klaraCatalog();
QStringList klaraPinned(const std::vector<AppEntry> &catalog);

} // namespace nexit
