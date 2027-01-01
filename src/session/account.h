#pragma once

#include <QString>
#include <QVariantMap>

#include <optional>

namespace nexit {

/// A person who can log in.
struct Account {
    QString userName, realName;

    /// "Ivan Petrov": IP
    [[nodiscard]] QString initials() const;
    /// {user, name, initials, color}; the color, of six, always stays the same.
    [[nodiscard]] QVariantMap toVariant() const;
    /// Who runs this program.
    static Account current();
};

/// The name of an account for a full name; "Иван Петров": ivanpetrov
[[nodiscard]] QString suggestUserName(const QString &realName);
/// What is wrong with it, for the person; nothing if it can be used.
[[nodiscard]] std::optional<QString> problemWithUserName(const QString &name);

} // namespace nexit
