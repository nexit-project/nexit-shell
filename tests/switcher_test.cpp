#include "core/simulated_shell.h"
#include "ui/window_switcher.h"

#include <QTest>

using namespace nexit;
using namespace Qt::StringLiterals;
using namespace std::chrono_literals;

/// The switcher with its keys, as in Sora.
struct Desk {
    SimulatedShell shell{[] {
        std::vector<AppEntry> apps(3);
        apps[0].id = kFilesAppId;
        apps[0].persistent = true;
        apps[1].id = u"a"_s;
        apps[2].id = u"b"_s;
        return apps;
    }(), {}, 0ms};
    WindowSwitcher switcher{&shell};
    bool alt = false, shift = false;

    void key(int k, bool press)
    {
        if (k == Qt::Key_Alt) alt = press;
        if (k == Qt::Key_Shift) shift = press;
        if (switcher.isOpen()) switcher.handleKey(k, press, alt, false, shift);
        else if (press) switcher.opens(k, alt, false, false, shift);
    }
    void tap(int k) { key(k, true); key(k, false); }
    [[nodiscard]] int focused() const { return shell.focusedWindow()->id; }
};

class SwitcherTest : public QObject {
    Q_OBJECT

private slots:
    void quickAltTabGoesBackAndForthUnseen()
    {
        Desk d;
        const int a = d.shell.openWindow(u"a"_s), b = d.shell.openWindow(u"b"_s);
        for (const int want : {a, b}) {
            d.key(Qt::Key_Alt, true);
            d.tap(Qt::Key_Tab);
            QVERIFY(d.shell.shellTakesKeyboard());
            QVERIFY(!d.switcher.visible());
            d.key(Qt::Key_Alt, false);
            QCOMPARE(d.focused(), want);
            QVERIFY(!d.shell.shellTakesKeyboard());
        }
    }

    void bothDirectionsAndEsc()
    {
        Desk d;
        const int files = d.shell.windows().front().id, a = d.shell.openWindow(u"a"_s), b = d.shell.openWindow(u"b"_s);
        d.key(Qt::Key_Alt, true);
        d.tap(Qt::Key_Tab);
        QTRY_VERIFY(d.switcher.visible());
        QCOMPARE(d.switcher.selected(), a);
        d.tap(Qt::Key_Tab);
        QCOMPARE(d.switcher.selected(), files);
        d.key(Qt::Key_Shift, true);
        d.tap(Qt::Key_Tab);
        d.key(Qt::Key_Shift, false);
        QCOMPARE(d.switcher.selected(), a);
        d.tap(Qt::Key_Escape);
        d.key(Qt::Key_Alt, false);
        QCOMPARE(d.focused(), b);
    }

    void minimizedAreLastAndComeBack()
    {
        Desk d;
        const int files = d.shell.windows().front().id, a = d.shell.openWindow(u"a"_s), b = d.shell.openWindow(u"b"_s);
        d.shell.minimizeWindow(a);
        d.shell.moveWindowToWorkspace(files, 1);
        d.shell.focusWindow(b);
        d.key(Qt::Key_Alt, true);
        d.tap(Qt::Key_Tab);
        QCOMPARE(d.switcher.ids(), (QList<int>{b, files, a}));
        d.key(Qt::Key_Alt, false);
        QCOMPARE(d.shell.currentWorkspace(), 1);
        d.tap(Qt::Key_Tab);
        QVERIFY(!d.switcher.isOpen()); // Tab alone
        d.key(Qt::Key_Alt, true);
        d.tap(Qt::Key_Tab);
        d.switcher.select(a);
        d.key(Qt::Key_Alt, false);
        QVERIFY(!d.shell.windowById(a)->minimized);
        QCOMPARE(d.focused(), a);
    }
};

QTEST_GUILESS_MAIN(SwitcherTest)
#include "switcher_test.moc"
