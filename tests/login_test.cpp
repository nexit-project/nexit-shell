#include "service.h"
#include "session/greeter.h"

#include <QSignalSpy>
#include <QTest>

using namespace nexit;
using namespace Qt::StringLiterals;

class LoginTest : public QObject {
    Q_OBJECT

private slots:
    void suggestsNames()
    {
        QCOMPARE(suggestUserName(u"Иван Петров"_s), u"ivanpetrov"_s);
        QCOMPARE(suggestUserName(u"1. José Щукин 2"_s), u"joseshtukin2"_s);
        QVERIFY(!problemWithUserName(u"ivan-2"_s));
        for (const auto &bad : {u""_s, u"2ivan"_s, u"Ivan"_s, u"a b"_s, u"иван"_s, u"../x"_s, u"-r"_s, u"root:"_s, u"a\n"_s}) QVERIFY2(problemWithUserName(bad), qPrintable(bad));
        QCOMPARE((Account{u"x"_s, u"Иван  Петров Иванов"_s}).initials(), u"ИИ"_s);
        QCOMPARE((Account{u"x"_s, u"ana"_s}).initials(), u"A"_s);
    }

    void logsIn()
    {
        Service s;
        s.reply = [](const QStringList &w) {
            if (w.first() == "accounts"_L1) return u"ok eva ivan Ivan%20Petrov eva Eva"_s;
            return w == QStringList{u"login"_s, u"eva"_s, u"да не"_s} ? u"ok"_s : u"error The%20password%20is%20wrong."_s;
        };
        Greeter g(&s.link);
        QCOMPARE(g.state(), u"wait"_s);
        QTRY_COMPARE(g.state(), u"login"_s);
        QCOMPARE(g.accounts().size(), 2);
        QCOMPARE(g.last(), 1);
        QSignalSpy refused(&g, &Greeter::refused);
        g.login(0, u"x"_s);
        QVERIFY(g.busy());
        QTRY_COMPARE(refused.size(), 1);
        QVERIFY(!g.busy());
        g.login(1, u"да не"_s);
        QTest::qWait(50);
        QVERIFY(g.busy() && refused.size() == 1); // the desktop comes
    }

    void makesTheFirstAccount()
    {
        Service s;
        Greeter g(&s.link);
        QTRY_COMPARE(g.state(), u"setup"_s);
        QSignalSpy refused(&g, &Greeter::refused);
        g.setUp(u" "_s, u"ivan"_s, u"a"_s, u"a"_s);
        g.setUp(u"Ivan"_s, u"Ivan!"_s, u"a"_s, u"a"_s);
        g.setUp(u"Ivan"_s, u"ivan"_s, u""_s, u""_s);
        g.setUp(u"Ivan"_s, u"ivan"_s, u"a"_s, u"b"_s);
        QCOMPARE(refused.size(), 4);
        QCOMPARE(s.asked.size(), 1);
        g.setUp(u"Ivan  Petrov"_s, u"ivan"_s, u"a"_s, u"a"_s);
        QTRY_COMPARE(s.asked.size(), 3);
        QCOMPARE(s.asked[1], (QStringList{u"create"_s, u"ivan"_s, u"Ivan Petrov"_s, u"a"_s}));
        QCOMPARE(s.asked[2], (QStringList{u"login"_s, u"ivan"_s, u"a"_s}));
    }

    void saysWhenNobodyAnswers()
    {
        Greeter alone(nullptr);
        QCOMPARE(alone.state(), u"broken"_s);
        int fds[2];
        QCOMPARE(::socketpair(AF_UNIX, SOCK_STREAM, 0, fds), 0);
        LoginLink link(fds[0]);
        Greeter g(&link);
        ::close(fds[1]);
        QTRY_COMPARE(g.state(), u"broken"_s);
    }

    void restarts()
    {
        Service s;
        Greeter g(&s.link);
        int status = -1;
        g.end = [&](int v) { status = v; };
        g.power(u"restart"_s);
        QCOMPARE(status, kRestartStatus);
        g.power(u"shutdown"_s);
        QCOMPARE(status, kShutdownStatus);
    }
};

QTEST_MAIN(LoginTest)
#include "login_test.moc"
