#pragma once

#include "core/task.h"

#include <QHash>
#include <QObject>
#include <QSocketNotifier>
#include <QStringList>

#include <memory>

namespace nexit {

/// The desktop and the login window end with these to restart the computer or
/// turn it off.
inline constexpr int kRestartStatus = 90, kShutdownStatus = 91;

/// The socket to who started the desktop (loginwindow of nexit-core), the only
/// one that can check a password or put the computer to sleep.
///
/// Both sides write lines of words in percent-encoding: "<number> <verb>
/// [<word>...]", answered with "<number> ok [<word>...]" or "<number> error
/// <what to show>".
class LoginLink : public QObject {
    Q_OBJECT

public:
    struct Reply {
        bool ok = false;
        QStringList words;
        [[nodiscard]] QString error() const { return ok ? QString() : words.value(0); }
    };

    /// Closes `fd` in the end.
    explicit LoginLink(int fd, QObject *parent = nullptr);
    ~LoginLink() override;

    /// The one in NEXIT_LOGIN_FD, which programs that are started do not get;
    /// null if there is none.
    static std::unique_ptr<LoginLink> fromEnvironment();

    Answer<Reply> ask(const QStringList &words);

private:
    void read();
    void lose();

    int m_fd;
    QSocketNotifier m_readable;
    QByteArray m_buffer;
    QHash<int, Answer<Reply>> m_open;
    int m_last = 0;
};

} // namespace nexit
