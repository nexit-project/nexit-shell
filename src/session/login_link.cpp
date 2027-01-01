#include "login_link.h"

#include <QUrl>

#include <cerrno>
#include <fcntl.h>
#include <sys/socket.h>
#include <unistd.h>
#include <utility>

namespace nexit {

using namespace Qt::StringLiterals;

LoginLink::LoginLink(int fd, QObject *parent) : QObject(parent), m_fd(fd), m_readable(fd, QSocketNotifier::Read)
{
    ::fcntl(fd, F_SETFD, FD_CLOEXEC);
    ::fcntl(fd, F_SETFL, ::fcntl(fd, F_GETFL) | O_NONBLOCK);
    connect(&m_readable, &QSocketNotifier::activated, this, &LoginLink::read);
}

LoginLink::~LoginLink()
{
    m_readable.setEnabled(false);
    if (m_fd >= 0) ::close(m_fd);
}

std::unique_ptr<LoginLink> LoginLink::fromEnvironment()
{
    bool ok = false;
    const int fd = qEnvironmentVariableIntValue("NEXIT_LOGIN_FD", &ok);
    qunsetenv("NEXIT_LOGIN_FD");
    return ok && ::fcntl(fd, F_GETFD) >= 0 ? std::make_unique<LoginLink>(fd) : nullptr;
}

Answer<LoginLink::Reply> LoginLink::ask(const QStringList &words)
{
    Answer<Reply> out;
    QByteArray line = QByteArray::number(++m_last);
    for (const auto &w : words) line += ' ' + QUrl::toPercentEncoding(w);
    line += '\n';
    m_open.insert(m_last, out);
    // Short enough to go at once. Who has gone gives an error and no signal.
    if (m_fd < 0 || ::send(m_fd, line.constData(), std::size_t(line.size()), MSG_NOSIGNAL) != line.size()) lose();
    line.fill('\0');
    return out;
}

void LoginLink::read()
{
    char part[4096];
    for (;;) {
        const auto n = ::read(m_fd, part, sizeof part);
        if (n > 0) m_buffer.append(part, n);
        else if (n < 0 && errno == EINTR) continue;
        else if (n < 0 && errno == EAGAIN) break;
        else return lose();
    }
    for (qsizetype end; (end = m_buffer.indexOf('\n')) >= 0;) {
        auto words = m_buffer.first(end).split(' ');
        m_buffer.remove(0, end + 1);
        const int number = words.takeFirst().toInt();
        if (words.isEmpty() || !m_open.contains(number)) continue;
        Reply r{.ok = words.takeFirst() == "ok"};
        for (const auto &w : std::as_const(words)) r.words << QUrl::fromPercentEncoding(w);
        m_open.take(number).give(r);
    }
}

void LoginLink::lose()
{
    m_readable.setEnabled(false);
    if (m_fd >= 0) ::close(std::exchange(m_fd, -1));
    for (const auto &answer : std::exchange(m_open, {})) answer.give({.words = {u"The login service does not answer."_s}});
}

} // namespace nexit
