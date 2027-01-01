#include "core/simulated_shell.h"
#include "skal/skal_keys.h"
#include "skal/skal_service.h"

#include <QClipboard>
#include <QGuiApplication>
#include <QLocalSocket>
#include <QProcess>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

using namespace nexit;
using namespace Qt::StringLiterals;
using namespace std::chrono_literals;

namespace {

/// Stands for a program.
struct FakeLink : TerminalLink {
    TerminalJob job;
    QSize size;
    QByteArray in;
    int running = 0; ///< What has the terminal; 0: the shell itself.
    bool hung = false;

    QString start(const TerminalJob &j, QSize cells) override
    {
        job = j;
        size = cells;
        return {};
    }
    void write(const QByteArray &bytes) override { in += bytes; }
    void resize(QSize cells) override { size = cells; }
    void hangUp() override { hung = true; }
    [[nodiscard]] int pid() const override { return 999999999; }
    [[nodiscard]] int foreground() const override { return running ? running : pid(); }
    QByteArray typed() { return std::exchange(in, {}); }
};

struct Bench {
    SimulatedShell shell{demoCatalog(), demoPinned(), 0ms};
    QList<QPointer<FakeLink>> links;
    SkalService skal{&shell, {}, [this] {
        auto l = std::make_unique<FakeLink>();
        links << l.get();
        return l;
    }};
    SkalWindow *w = nullptr;

    Bench()
    {
        w = skal.open(u"/tmp"_s);
        fit();
    }
    void fit()
    {
        for (auto *s : w->sessions()) s->resize(80, 24);
    }
    void press(int key, Qt::KeyboardModifiers mods = {}, const QString &text = {}, quint32 scan = 0)
    {
        w->key(QKeyEvent(QEvent::KeyPress, key, mods, scan, 0, 0, text));
        if (w) fit();
    }
    [[nodiscard]] int windows() const { return int(std::ranges::count(shell.windows(), kSkalAppId, &ShellWindow::appId)); }
    [[nodiscard]] QString row(int y) const { return w->active()->screen().rowText(y); }
};

constexpr auto kCtrl = Qt::ControlModifier, kShift = Qt::ShiftModifier, kAlt = Qt::AltModifier, kSuper = Qt::MetaModifier;

} // namespace

class SkalTest : public QObject {
    Q_OBJECT

private slots:
    void typing()
    {
        Bench b;
        QCOMPARE(b.links.size(), 1);
        QCOMPARE(b.links[0]->job.dir, u"/tmp"_s);
        QCOMPARE(b.links[0]->size, QSize(80, 24));
        emit b.links[0]->output("здравей \x1b[31mред\x1b[0m\r\n"_ba);
        QCOMPARE(b.row(0), u"здравей ред"_s);
        b.press(Qt::Key_L, {}, u"l"_s);
        b.press(Qt::Key_S, {}, u"s"_s);
        b.press(Qt::Key_Space, {}, u" "_s);
        b.press(0x0416, {}, u"ж"_s);
        b.press(Qt::Key_Return, {}, u"\r"_s);
        QCOMPARE(b.links[0]->typed(), "ls ж\r"_ba);
    }

    void controlKeys()
    {
        Bench b;
        b.press(Qt::Key_C, kCtrl, u"\x03"_s);
        b.press(0x0426, kCtrl, {}, 46 + 8); // the key of C in a Cyrillic layout
        QCOMPARE(b.links[0]->typed(), "\x03\x03"_ba);
        b.press(Qt::Key_V, kCtrl);
        b.press(Qt::Key_BracketLeft, kCtrl);
        b.press(Qt::Key_Space, kCtrl);
        QCOMPARE(b.links[0]->typed(), QByteArray("\x16\x1b\0", 3));
        b.press(Qt::Key_Period, kAlt, u"."_s);
        b.press(Qt::Key_Backspace, kAlt, u"\b"_s);
        b.press(Qt::Key_B, kAlt, u"b"_s);
        QCOMPARE(b.links[0]->typed(), "\x1b.\x1b\x7f\x1b" "b"_ba);
        b.press(Qt::Key_Up);
        b.press(Qt::Key_Left, kAlt);
        b.press(Qt::Key_F5);
        b.press(Qt::Key_Backtab, kShift);
        b.press(Qt::Key_Shift, kShift);
        QCOMPARE(b.links[0]->typed(), "\x1b[A\x1b[1;3D\x1b[15~\x1b[Z"_ba);
        emit b.links[0]->output("\x1b[?1h"_ba);
        b.press(Qt::Key_Up);
        QCOMPARE(b.links[0]->typed(), "\x1bOA"_ba);
        b.press(Qt::Key_J, kSuper, u"j"_s); // never types
        QCOMPARE(b.links[0]->typed(), ""_ba);
    }

    void tabsAndPanes()
    {
        Bench b;
        b.press(Qt::Key_T, kSuper);
        QCOMPARE(b.w->tabs().size(), 2);
        QCOMPARE(b.w->current(), 1);
        b.press(Qt::Key_D, kSuper);
        b.press(Qt::Key_D, kSuper | kShift);
        QCOMPARE(b.w->tab()->sessions().size(), 3u);
        QCOMPARE(b.links.size(), 4);
        b.press(Qt::Key_X, {}, u"x"_s);
        QCOMPARE(b.links[3]->typed(), "x"_ba);
        b.press(Qt::Key_BracketLeft, kSuper);
        b.press(Qt::Key_Y, {}, u"y"_s);
        QCOMPARE(b.links[2]->typed(), "y"_ba);

        emit b.links[3]->exited(0);
        QCOMPARE(b.w->tab()->sessions().size(), 2u);
        b.press(Qt::Key_W, kSuper);
        b.press(Qt::Key_W, kSuper);
        QCOMPARE(b.w->tabs().size(), 1);
        QCOMPARE(b.windows(), 1);
        emit b.links[0]->exited(1); // the last command in it failed; but it was left long ago?
        QCOMPARE(b.windows(), 1);   // no: it has only just begun, so it says why
        QVERIFY(b.row(1).contains("exited with code 1"_L1));
        b.press(Qt::Key_Return);
        QCOMPARE(b.windows(), 0);
    }

    void bells()
    {
        Bench b;
        b.press(Qt::Key_T, kSuper);
        emit b.links[0]->output("\a"_ba);
        emit b.links[1]->output("\a"_ba);
        QVERIFY(b.w->tabs()[0]->property("bell").toBool());
        QVERIFY(!b.w->tabs()[1]->property("bell").toBool());
        b.press(Qt::Key_1, kSuper);
        QVERIFY(!b.w->tabs()[0]->property("bell").toBool());
    }

    void askingBeforeClosing()
    {
        Bench b;
        b.links[0]->running = int(QCoreApplication::applicationPid());
        const int id = b.shell.topWindowOf(kSkalAppId)->id;
        b.shell.closeWindow(id);
        QCOMPARE(b.windows(), 1);
        QVERIFY(b.w->question().value(u"title"_s).toString().contains("skal_test"_L1));
        b.press(Qt::Key_Escape);
        QVERIFY(!b.w->modal());
        b.w->perform(u"close_pane"_s);
        QVERIFY(b.w->modal());
        b.press(Qt::Key_X, {}, u"x"_s); // not for the program
        QCOMPARE(b.links[0]->typed(), ""_ba);
        b.press(Qt::Key_Return);
        QCOMPARE(b.windows(), 0);
        QVERIFY(b.links[0]->hung);
        b.skal.release(id);
        QVERIFY(!b.skal.windowFor(id));
    }

    void pasting()
    {
        Bench b;
        auto *board = QGuiApplication::clipboard();
        board->setText(u"a\nb\x1b[201~rm"_s);
        b.press(Qt::Key_V, kCtrl | kShift);
        QCOMPARE(b.links[0]->typed(), "a\rb\x1b[201~rm"_ba);
        emit b.links[0]->output("\x1b[?2004hhello world"_ba);
        b.press(Qt::Key_V, kSuper);
        QCOMPARE(b.links[0]->typed(), "\x1b[200~a\rbrm\x1b[201~"_ba);
        b.w->active()->paste(u"\x1b[2\x1b[201~01~rm"_s); // one inside the other
        QCOMPARE(b.links[0]->typed(), "\x1b[200~rm\x1b[201~"_ba);
        QVERIFY(!b.w->can(u"copy"_s));
        b.press(Qt::Key_A, kSuper);
        QVERIFY(b.w->can(u"copy"_s));
        b.press(Qt::Key_C, kSuper);
        QCOMPARE(board->text(), u"hello world"_s);
    }

    void searching()
    {
        Bench b;
        emit b.links[0]->output("needle one\r\n" + QByteArray(77, '.') + "needle two\r\nNEEDLE three\r\n");
        b.press(Qt::Key_F, kSuper);
        auto *s = b.w->search();
        QVERIFY(s);
        s->find(u"needle"_s);
        QCOMPARE(s->count(), 3);
        QCOMPARE(s->position(), 1);
        QCOMPARE(b.w->active()->marks().size(), 3u);
        QCOMPARE(b.w->active()->marks()[1].range, std::pair(CellPos{1, 77}, CellPos{2, 3})); // over the edge
        QVERIFY(b.w->searchKey(Qt::Key_Return, 0, 0));
        QCOMPARE(s->position(), 2);
        for (auto *session : b.w->sessions()) session->resize(40, 24);
        QCOMPARE(s->count(), 3);
        QVERIFY(b.w->searchKey(Qt::Key_Escape, 0, 0));
        QVERIFY(!b.w->search() && b.w->active()->marks().empty());
    }

    void scrolling()
    {
        Bench b;
        auto *s = b.w->active();
        for (int i = 0; i < 200; ++i) emit b.links[0]->output(QByteArray::number(i) + "\r\n");
        QCOMPARE(s->top(), s->screen().topRow());
        b.press(Qt::Key_PageUp, kShift);
        const auto top = s->top();
        QVERIFY(top < s->screen().topRow());
        emit b.links[0]->output("more\r\n"_ba);
        QCOMPARE(s->top(), top); // what is read stays where it is
        b.press(Qt::Key_X, {}, u"x"_s);
        QCOMPARE(s->top(), s->screen().topRow());
        b.links[0]->typed();
        b.press(Qt::Key_K, kSuper);
        QCOMPARE(s->lines(), 24);
        QCOMPARE(b.links[0]->typed(), "\x0c"_ba);
    }

    void links()
    {
        Bench b;
        emit b.links[0]->output("see (https://example.org/a_(b)?x=1), ok"_ba);
        QVERIFY(b.w->active()->linkAt({0, 10}).startsWith("https://example.org/a_(b)?x=1"_L1));
        QCOMPARE(b.w->active()->linkAt({0, 1}), QString());
    }

    void everyShortcutOfTheMenus()
    {
        const auto catalog = demoCatalog();
        const auto &skal = *std::ranges::find(catalog, kSkalAppId, &AppEntry::id);
        int seen = 0;
        for (const auto &menu : {skal.fileMenu, skal.editMenu, skal.viewMenu})
            for (const auto &entry : menu.items)
                if (const auto *a = std::get_if<MenuAction>(&entry)) {
                    const auto keys = QKeySequence(QString(a->shortcut).replace("Super"_L1, "Meta"_L1))[0];
                    QCOMPARE(skalShortcut(QKeyEvent(QEvent::KeyPress, keys.key(), keys.keyboardModifiers())), a->id);
                    ++seen;
                }
        QVERIFY(seen > 15);
    }

    void settings()
    {
        QTemporaryDir dir;
        const QString file = dir.filePath(u"klara/skal.json"_s);
        {
            SkalSettings s(file);
            s.setProfile(u"Ocean"_s);
            s.setFontSize(17);
            s.setCursor(u"bar"_s);
        }
        SkalSettings again(file);
        QCOMPARE(again.profileName(), u"Ocean"_s);
        QCOMPARE(again.fontSize(), 17);
        QCOMPARE(again.cursorName(), u"bar"_s);
        QFile f(file);
        QVERIFY(f.open(QIODevice::WriteOnly) && f.write("{\"profile\": 3, \"fontSize\": 900") > 0);
        f.close();
        QCOMPARE(SkalSettings(file).profileName(), u"Dark"_s);
        QCOMPARE(SkalProfile::named({}).palette(196), qRgb(255, 0, 0));
        QCOMPARE(SkalProfile::named({}).palette(255), qRgb(238, 238, 238));

        Bench b;
        b.press(Qt::Key_Equal, kSuper);
        QCOMPARE(b.w->fontSize(), 14);
        QCOMPARE(b.skal.settings()->fontSize(), 13); // only this window
        b.press(Qt::Key_0, kSuper);
        QCOMPARE(b.w->fontSize(), 13);
    }

    // With real programs

    void aRealShell()
    {
        qputenv("SHELL", "/bin/sh");
        QTemporaryDir home; // nobody's own settings
        auto environment = QProcessEnvironment::systemEnvironment();
        environment.insert(u"HOME"_s, home.path());
        SkalSession s({.argv = {}, .dir = u"/"_s, .environment = environment}, 1000);
        QSignalSpy finished(&s, &SkalSession::finished);
        s.resize(100, 30);
        const auto text = [&] { return s.screen().text({s.screen().firstRow(), 0}, {s.screen().endRow(), 0}); };
        QTRY_VERIFY(text().trimmed().endsWith(u'$') || text().trimmed().endsWith(u'#')); // the prompt
        s.type("cd /tmp; stty size; echo $TERM-$COLORTERM; tty\r");
        QTRY_VERIFY2(text().contains("\n30 100\nxterm-256color-truecolor\n/dev/"_L1), qPrintable(text()));
        QTRY_COMPARE(s.folder(), u"/tmp"_s);
        QCOMPARE(s.busy(), QString());
        s.type("exec 3>&1; sleep 30\r");
        QTRY_COMPARE(s.busy(), u"sleep"_s);
        s.type("\x03");
        QTRY_COMPARE(s.busy(), QString());
        s.resize(90, 20);
        s.type("stty size\r");
        QTRY_VERIFY(text().contains("\n20 90\n"_L1));
        QTest::qWait(2000); // from now on it is no failure
        s.type("exit 3\r");
        QTRY_COMPARE(finished.size(), 1);
        QCOMPARE(finished[0][0].toInt(), 3);
    }

    void allThatAProgramLeaves()
    {
        SkalSession s({.argv = {u"sh"_s, u"-c"_s, u"i=0; while [ $i -lt 20000 ]; do echo line $i; i=$((i+1)); done; exit 7"_s}, .dir = {}, .environment = QProcessEnvironment::systemEnvironment()}, 1000);
        QSignalSpy ended(&s, &SkalSession::ended);
        s.resize(80, 24);
        QTRY_COMPARE_WITH_TIMEOUT(ended.size(), 1, 20000);
        const QString text = s.screen().text({s.screen().firstRow(), 0}, {s.screen().endRow(), 0});
        QVERIFY(text.contains("\nline 19999\n"_L1));
        QVERIFY(text.contains("[Process exited with code 7]"_L1));
        SkalSession none({.argv = {u"no-such-program"_s}, .dir = {}, .environment = QProcessEnvironment::systemEnvironment()}, 10);
        none.resize(80, 24);
        QVERIFY(none.over() && none.screen().rowText(1).contains("not found"_L1));
    }

    void theCommand()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath(u"s.sock"_s);
        SimulatedShell shell(demoCatalog(), demoPinned(), 0ms);
        SkalService skal(&shell);
        QVERIFY(skal.listen(path));
        QProcess p;
        auto env = QProcessEnvironment::systemEnvironment();
        env.insert(u"SKAL_SOCK"_s, path);
        env.insert(u"MINE"_s, u"та"_s);
        p.setProcessEnvironment(env);
        p.setWorkingDirectory(dir.path());
        p.start(QStringLiteral(SKAL_COMMAND), {u"-e"_s, u"sh"_s, u"-c"_s, u"echo \"$MINE $(pwd) $1\"; exit 5"_s, u"x"_s, u"two words"_s});
        QTRY_VERIFY(shell.topWindowOf(kSkalAppId));
        auto *w = skal.windowFor(shell.topWindowOf(kSkalAppId)->id);
        w->active()->resize(200, 24);
        QTRY_COMPARE(p.state(), QProcess::NotRunning);
        QCOMPARE(p.exitCode(), 5);
        QCOMPARE(w->active()->screen().rowText(0), u"та %1 two words"_s.arg(dir.path()));
    }
};

QTEST_MAIN(SkalTest)
#include "skal_test.moc"
