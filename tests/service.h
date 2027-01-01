#pragma once

#include "session/login_link.h"

#include <QSocketNotifier>
#include <QUrl>

#include <functional>
#include <sys/socket.h>
#include <unistd.h>

namespace nexit {

/// Stands in for loginwindow at the other end of a LoginLink.
struct Service : QObject {
    Service() : Service(pair()) {}
    ~Service() override { ::close(m_fd); }

    LoginLink link;
    /// "ok ..." or "error ...", encoded.
    std::function<QString(const QStringList &)> reply = [](const QStringList &) { return QStringLiteral("ok"); };
    QList<QStringList> asked;

private:
    static std::pair<int, int> pair()
    {
        int fds[2];
        return ::socketpair(AF_UNIX, SOCK_STREAM, 0, fds) == 0 ? std::pair(fds[0], fds[1]) : std::pair(-1, -1);
    }
    explicit Service(std::pair<int, int> fds) : link(fds.first), m_fd(fds.second), m_readable(fds.second, QSocketNotifier::Read)
    {
        connect(&m_readable, &QSocketNotifier::activated, this, [this] {
            char part[1024];
            const auto n = ::read(m_fd, part, sizeof part);
            if (n <= 0) return m_readable.setEnabled(false);
            m_buffer.append(part, n);
            for (qsizetype end; (end = m_buffer.indexOf('\n')) >= 0; m_buffer.remove(0, end + 1)) {
                QStringList words;
                for (const auto &w : m_buffer.first(end).split(' ')) words << QUrl::fromPercentEncoding(w);
                const QString number = words.takeFirst();
                asked << words;
                const QByteArray out = (number + u' ' + reply(words) + u'\n').toLatin1();
                [[maybe_unused]] const auto sent = ::write(m_fd, out.constData(), std::size_t(out.size()));
            }
        });
    }

    int m_fd;
    QSocketNotifier m_readable;
    QByteArray m_buffer;
};

} // namespace nexit
