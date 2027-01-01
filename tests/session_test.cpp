#include "core/simulated_shell.h"
#include "service.h"
#include "session/session.h"

#include <QTemporaryDir>
#include <QTest>

using namespace nexit;
using namespace Qt::StringLiterals;
using namespace std::chrono_literals;

namespace {
std::vector<AppEntry> apps()
{
    return {{.id = kFilesAppId, .name = u"Files"_s, .persistent = true}, {.id = u"a"_s, .name = u"Alpha"_s}, {.id = u"b"_s, .name = u"Beta"_s}};
}

struct Bench {
    explicit Bench(const QString &dir) : shell(apps(), {}, 1ms), session(&shell, dir)
    {
        session.patience = 200ms;
        session.controlsPower = true;
        session.end = [this](int s) { status = s; };
    }
    SimulatedShell shell;
    Session session;
    std::optional<int> status;
    QString title() const { return session.dialog()[u"title"_s].toString(); }
    bool runs(const QString &id) const
    {
        return std::ranges::any_of(shell.runningApps(), [&](const auto &r) { return r.first == id; });
    }
};
} // namespace

class SessionTest : public QObject {
    Q_OBJECT
    QTemporaryDir m_dir;
    QString dir(const char *name) const { return m_dir.filePath(QString::fromLatin1(name)); }

private slots:
    void locks()
    {
        Bench b(dir("lock"));
        QVERIFY(!b.session.can(u"lock"_s) && !b.session.can(u"sleep"_s));
        b.session.lock();
        QVERIFY(!b.session.locked()); // nobody could check the password
        QCOMPARE(b.title(), u"The screen can’t be locked."_s);
        b.session.answer(0);

        Service s;
        s.reply = [](const QStringList &w) { return w.first() != "unlock"_L1 || w.value(1) == "a b%"_L1 ? u"ok"_s : u"error The%20password%20is%20wrong."_s; };
        b.session.setLink(&s.link);
        b.session.canSleep = true;
        b.session.drawing = 1ms;
        QVERIFY(b.session.can(u"lock"_s) && b.session.can(u"sleep"_s));
        b.session.act(u"logout"_s);
        b.session.act(u"sleep"_s);
        QVERIFY(b.session.locked() && !b.session.asking() && b.shell.shellTakesKeyboard());
        QTRY_COMPARE(s.asked, (QList<QStringList>{{u"locked"_s}, {u"sleep"_s}}));
        b.session.act(u"logout"_s);
        QVERIFY(!b.session.asking());

        QString why;
        connect(&b.session, &Session::refused, &s, [&](const QString &w) { why = w; });
        b.session.unlock(u"x"_s);
        QTRY_COMPARE(why, u"The password is wrong."_s);
        QVERIFY(b.session.locked());
        b.session.unlock(u"a b%"_s);
        QTRY_VERIFY(!b.session.locked());
        QVERIFY(!b.shell.shellTakesKeyboard() && !b.status);
    }

    void remembersHowItLocks()
    {
        {
            Bench b(dir("after"));
            QCOMPARE(b.session.lockAfter(), 10);
            b.session.setLockAfter(3);
            b.session.setReopen(false);
        }
        Bench b(dir("after"));
        QVERIFY(b.session.lockAfter() == 3 && !b.session.reopen());
    }

    void cancelStays()
    {
        Bench b(dir("cancel"));
        b.shell.openWindow(u"a"_s);
        b.session.act(u"shutdown"_s);
        QCOMPARE(b.title(), u"Are you sure you want to shut down your computer now?"_s);
        QCOMPARE(b.session.countdown(), u"The computer will shut down automatically in 60 seconds."_s);
        QVERIFY(b.shell.shellTakesKeyboard());
        b.session.handleKey(QKeyEvent(QEvent::KeyPress, Qt::Key_Escape, Qt::NoModifier));
        QVERIFY(!b.session.asking() && !b.shell.shellTakesKeyboard());
        QTest::qWait(100);
        QVERIFY(!b.status && b.runs(u"a"_s));
    }

    void leavesAndOpensAgain()
    {
        {
            Bench b(dir("again"));
            b.shell.openWindow(u"a"_s);
            b.session.act(u"restart"_s);
            b.session.handleKey(QKeyEvent(QEvent::KeyPress, Qt::Key_Return, Qt::NoModifier));
            QTRY_COMPARE(b.status, std::optional(kRestartStatus));
            QVERIFY(!b.runs(u"a"_s));
        }
        Bench b(dir("again"));
        b.session.restore().detach();
        QTRY_VERIFY(b.runs(u"a"_s));
        QVERIFY(!b.runs(u"b"_s));
        Bench c(dir("again")); // only once
        c.session.restore().detach();
        QTest::qWait(50);
        QVERIFY(!c.runs(u"a"_s));
    }

    void startsEmptyIfAskedTo()
    {
        {
            Bench b(dir("empty"));
            b.shell.openWindow(u"a"_s);
            b.session.setReopen(false);
            b.session.act(u"logout"_s);
            b.session.answer(1);
            QTRY_COMPARE(b.status, std::optional(0));
        }
        Bench b(dir("empty"));
        QVERIFY(!b.session.reopen());
        b.session.restore().detach();
        QTest::qWait(50);
        QVERIFY(!b.runs(u"a"_s));
    }

    void anAppThatStaysIsNamed()
    {
        Bench b(dir("stays"));
        b.shell.openWindow(u"a"_s);
        b.shell.registerCloseGuard(u"a"_s, [](const QList<int> &) { return true; });
        b.session.act(u"logout"_s);
        b.session.answer(1);
        QTRY_COMPARE(b.title(), u"“Alpha” is still open."_s);
        b.session.answer(0);
        QVERIFY(!b.status);
        b.session.act(u"logout"_s); // it can be tried again
        b.session.answer(1);
        QTRY_COMPARE(b.title(), u"“Alpha” is still open."_s);
        b.session.answer(1);
        QTRY_COMPARE(b.status, std::optional(0));
    }

    void onlyWhatTheStarterAllows()
    {
        Bench b(dir("power"));
        b.session.controlsPower = false;
        QVERIFY(!b.session.can(u"shutdown"_s) && !b.session.can(u"sleep"_s) && b.session.can(u"logout"_s));
        b.session.act(u"shutdown"_s);
        QVERIFY(!b.session.asking());
    }
};

QTEST_MAIN(SessionTest)
#include "session_test.moc"
