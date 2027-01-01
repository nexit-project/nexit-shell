#include "greeter.h"

#include <utility>

namespace nexit {

using namespace Qt::StringLiterals;

namespace {
Greeter *s_instance = nullptr;
}

Greeter::Greeter(LoginLink *link, QObject *parent) : QObject(parent), m_link(link)
{
    s_instance = this;
    load().detach();
}

Greeter::~Greeter()
{
    if (s_instance == this) s_instance = nullptr;
}

Greeter *Greeter::create(QQmlEngine *, QJSEngine *)
{
    QQmlEngine::setObjectOwnership(s_instance, QQmlEngine::CppOwnership);
    return s_instance;
}

QVariantList Greeter::accounts() const
{
    QVariantList out;
    for (const auto &a : m_accounts) out << a.toVariant();
    return out;
}

void Greeter::setBusy(bool on)
{
    if (std::exchange(m_busy, on) != on) emit changed();
}

/// "ok <last> [<user> <full name>]..."
Task<> Greeter::load()
{
    const QPointer<Greeter> there(this);
    const auto reply = m_link ? co_await m_link->ask({u"accounts"_s}) : LoginLink::Reply{};
    if (!there) co_return;
    m_state = !reply.ok ? u"broken"_s : reply.words.size() < 3 ? u"setup"_s : u"login"_s;
    for (qsizetype i = 1; reply.ok && i + 1 < reply.words.size(); i += 2) {
        if (reply.words[i] == reply.words[0]) m_last = int(m_accounts.size());
        m_accounts << Account{reply.words[i], reply.words[i + 1]};
    }
    emit changed();
}

Task<> Greeter::enter(QString userName, QString password)
{
    if (m_busy || !m_link) co_return;
    setBusy(true);
    const QPointer<Greeter> there(this);
    const auto reply = co_await m_link->ask({u"login"_s, userName, password});
    // After a success the desktop comes; until then there is nothing to type.
    if (!there || reply.ok) co_return;
    setBusy(false);
    emit refused(reply.error());
}

void Greeter::setUp(const QString &realName, const QString &userName, const QString &password, const QString &again)
{
    const QString name = realName.simplified();
    if (name.isEmpty()) return emit refused(u"Type your name."_s);
    if (name.contains(u':')) return emit refused(u"A name cannot have a colon."_s);
    if (const auto problem = problemWithUserName(userName)) return emit refused(*problem);
    if (password.isEmpty()) return emit refused(u"Type a password."_s);
    if (password != again) return emit refused(u"The passwords are not the same."_s);
    make({userName, name}, password).detach();
}

Task<> Greeter::make(Account account, QString password)
{
    if (m_busy || !m_link) co_return;
    setBusy(true);
    const QPointer<Greeter> there(this);
    const auto reply = co_await m_link->ask({u"create"_s, account.userName, account.realName, password});
    if (!there) co_return;
    setBusy(false);
    if (!reply.ok) {
        emit refused(reply.error());
        co_return;
    }
    // If the login fails now, the account is there to try again.
    m_accounts = {account};
    m_last = 0;
    m_state = u"login"_s;
    emit changed();
    enter(account.userName, password).detach();
}

void Greeter::power(const QString &action)
{
    if (m_busy) return;
    if (action == "restart"_L1) return end(kRestartStatus);
    if (action == "shutdown"_L1) return end(kShutdownStatus);
    if (!m_link) return;
    [](Greeter *self, Answer<LoginLink::Reply> answer) -> Task<> {
        const QPointer<Greeter> there(self);
        const auto reply = co_await answer;
        if (there && !reply.ok) emit self->refused(reply.error());
    }(this, m_link->ask({u"sleep"_s})).detach();
}

} // namespace nexit
