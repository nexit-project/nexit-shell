#include "core/simulated_shell.h"

#include <QTest>

using namespace nexit;
using namespace Qt::StringLiterals;
using namespace std::chrono_literals;

namespace {

const QSizeF screen(1600, 1000);
const QRectF work(0, 30, 1600, 880);

AppEntry entry(const QString &id, const QString &name, bool files = false)
{
    AppEntry a;
    a.id = id;
    a.name = name;
    a.iconName = u"x"_s;
    a.persistent = a.hasSettings = files;
    return a;
}

/// Klara Files with one window, and programs that do not run yet.
struct Shell : SimulatedShell {
    Shell() : SimulatedShell({entry(kFilesAppId, u"Klara Files"_s, true), entry(u"a"_s, u"A"_s), entry(u"b"_s, u"B"_s)}, {kFilesAppId}, 0ms) { setScreen(screen, work); }
    [[nodiscard]] const ShellWindow &only() const { return windows().front(); }
    [[nodiscard]] QList<int> ids(bool visibleOnly = false) const
    {
        QList<int> out;
        for (const auto &w : windows())
            if (!visibleOnly || !w.minimized) out << w.id;
        return out;
    }
    [[nodiscard]] bool runs(const QString &id) const
    {
        for (const auto &[app, state] : runningApps())
            if (app == id) return true;
        return false;
    }
};

} // namespace

class ShellTest : public QObject {
    Q_OBJECT

private slots:
    void zoomAndBack()
    {
        Shell s;
        const auto before = s.only();
        s.toggleZoom(before.id);
        QCOMPARE(s.only().rect, work);
        QVERIFY(s.only().zoomed);
        s.toggleZoom(before.id);
        QCOMPARE(s.only().rect, before.rect);
        QVERIFY(!s.only().zoomed && !s.only().restoreRect);
    }

    void fullscreenAndBack()
    {
        Shell s;
        const auto before = s.only();
        s.toggleFullscreen(before.id);
        QCOMPARE(s.only().rect, QRectF({}, screen));
        QCOMPARE(s.fullscreenWindowId(), before.id);
        s.toggleFullscreen(before.id);
        QCOMPARE(s.only().rect, before.rect);
        QVERIFY(!s.fullscreenWindow());
    }

    void fullscreenFromZoomReturnsToTheFormerRect()
    {
        Shell s;
        const auto before = s.only();
        s.toggleZoom(before.id);
        s.toggleFullscreen(before.id);
        s.toggleFullscreen(before.id);
        QCOMPARE(s.only().rect, before.rect);
        QVERIFY(!s.only().zoomed);
    }

    void movingOrResizingEndsZoom()
    {
        Shell s;
        const int id = s.only().id;
        s.toggleZoom(id);
        s.moveWindow(id, {10, 10});
        QVERIFY(!s.only().zoomed);
        s.toggleZoom(id);
        s.resizeWindow(id, {100, 100, 500, 400});
        QVERIFY(!s.only().zoomed);
        QCOMPARE(s.only().rect, QRectF(100, 100, 500, 400));
    }

    void notUnderThePane()
    {
        Shell s;
        s.moveWindow(s.only().id, {0, -2000});
        QCOMPARE(s.only().rect.top(), work.top());
    }

    void newScreenRefitsZoomed()
    {
        Shell s;
        s.toggleZoom(s.only().id);
        const QRectF smaller(0, 30, 1200, 670);
        s.setScreen({1200, 800}, smaller);
        QCOMPARE(s.only().rect, smaller);
    }

    void superAndArrows()
    {
        Shell s;
        const auto before = s.only();
        const auto go = [&](Direction d) { s.snapTowards(before.id, d); return s.only(); };
        QCOMPARE(go(Direction::Left).rect, QRectF(0, 30, 800, 880));
        QCOMPARE(go(Direction::Right).rect, QRectF(800, 30, 800, 880));
        QCOMPARE(go(Direction::Down).rect, QRectF(800, 470, 800, 440));
        QVERIFY(go(Direction::Up).snap == SnapZone(1, 0));
        QVERIFY(go(Direction::Up).snap == SnapZone(1, -1));
        QVERIFY(go(Direction::Up).zoomed);
        QVERIFY(!s.only().snap);
        QCOMPARE(go(Direction::Down).rect, before.rect);
        go(Direction::Left);
        const auto back = go(Direction::Left);
        QCOMPARE(back.rect, before.rect);
        QVERIFY(!back.snap && !back.restoreRect);
    }

    void snappedFollowsTheWorkArea()
    {
        Shell s;
        const auto before = s.only();
        s.snapWindow(before.id, SnapZone{1, 0});
        s.setScreen({1200, 800}, {0, 30, 1200, 670});
        QCOMPARE(s.only().rect, QRectF(600, 30, 600, 670));
        s.toggleFullscreen(before.id);
        s.toggleFullscreen(before.id);
        QCOMPARE(s.only().rect, before.rect);
        QVERIFY(!s.only().snap);
    }

    void draggingToTheTopFillsTheScreen()
    {
        Shell s;
        const auto before = s.only();
        s.dragWindow(before.id, {5, 5}, {700, 400});
        QVERIFY(!s.snapPreview());
        s.endDrag(before.id);
        QCOMPARE(s.only().rect, before.rect.translated(5, 5));
        s.dragWindow(before.id, {0, -500}, {700, 1});
        QCOMPARE(s.snapPreview()->rect, work);
        s.endDrag(before.id, true);
        QVERIFY(!s.only().zoomed);
        s.dragWindow(before.id, {}, {700, 1});
        s.endDrag(before.id);
        QVERIFY(s.only().zoomed && !s.snapPreview());
    }

    void largeWindowStaysInItsCorner()
    {
        QCOMPARE((SnapZone{1, 1}.within({0, 30, 1000, 700}, SizeLimits{{600, 400}})), QRectF(400, 330, 600, 400));
    }

    void newWindowsOpenOnTheCurrentWorkspace()
    {
        Shell s;
        QCOMPARE(s.workspaceCount(), 2);
        s.switchWorkspace(1);
        const int id = s.openWindow(u"a"_s, u"Hello"_s);
        QCOMPARE(s.windowById(id)->workspace, 1);
        QCOMPARE(s.windowById(id)->title, u"Hello"_s);
        QCOMPARE(s.focusedAppId(), u"a"_s);
        QCOMPARE(s.windowsOf(1).size(), 1);
    }

    void switchingMovesTheFocusAndEndsSpread()
    {
        Shell s;
        s.switchWorkspace(1);
        s.openWindow(u"a"_s);
        s.requestSpread();
        s.switchWorkspace(0);
        QVERIFY(!s.spreadActive());
        QCOMPARE(s.focusedAppId(), kFilesAppId);
    }

    void focusingJumpsToTheWorkspace()
    {
        Shell s;
        const int files = s.only().id;
        s.switchWorkspace(1);
        s.focusWindow(files);
        QCOMPARE(s.currentWorkspace(), 0);
        s.switchWorkspace(1);
        s.openWindow(u"a"_s);
        s.switchWorkspace(0);
        s.activate(u"a"_s);
        QCOMPARE(s.currentWorkspace(), 1);
        QCOMPARE(s.focusedAppId(), u"a"_s);
    }

    void removingAWorkspace()
    {
        Shell s;
        s.addWorkspace();
        s.switchWorkspace(2);
        const int id = s.openWindow(u"a"_s);
        s.removeWorkspace(2);
        QCOMPARE(s.workspaceCount(), 2);
        QCOMPARE(s.windowById(id)->workspace, 1);
        QCOMPARE(s.currentWorkspace(), 1);
        s.removeWorkspace(0);
        s.removeWorkspace(0);
        QCOMPARE(s.workspaceCount(), 1);
    }

    void movingToAWorkspaceKeepsTheRect()
    {
        Shell s;
        const auto before = s.only();
        s.moveWindowToWorkspace(before.id, 1);
        QCOMPARE(s.only().workspace, 1);
        QCOMPARE(s.only().rect, before.rect);
        QVERIFY(s.windowsOf(0).isEmpty());
    }

    void spreadOfAnAppOrAll()
    {
        Shell s;
        s.requestSpread(u"a"_s);
        QVERIFY(s.spreadActive());
        QCOMPARE(s.spreadAppId(), u"a"_s);
        s.requestSpread();
        QVERIFY(s.spreadActive() && s.spreadAppId().isEmpty());
        s.dismissSpread();
        QVERIFY(!s.spreadActive());
    }

    void inProcessAppsHandleTheirMenusFirst()
    {
        Shell s;
        QStringList got;
        s.registerMenuHandler(kFilesAppId, [&](const QString &id) { got << id; return id == "new_window"_L1; });
        s.performMenuAction(kFilesAppId, u"new_window"_s);
        QCOMPARE(got, QStringList{u"new_window"_s});
        QCOMPARE(s.windows().size(), 1u);
    }

    void focusDesktopDoesNotRaise()
    {
        Shell s;
        s.openWindow(u"a"_s);
        const auto order = s.ids();
        s.focusDesktop();
        QCOMPARE(s.focusedAppId(), kFilesAppId);
        QCOMPARE(s.ids(), order);
    }

    void hideOthersLeavesAloneWhatWasMinimizedByHand()
    {
        Shell s;
        const int byHand = s.openWindow(u"b"_s), b = s.openWindow(u"b"_s), a = s.openWindow(u"a"_s);
        s.minimizeWindow(byHand);
        s.performMenuAction(u"a"_s, u"hide_others"_s);
        QCOMPARE(s.ids(true), QList<int>{a});
        s.performMenuAction(u"a"_s, u"show_all"_s);
        QVERIFY(!s.windowById(b)->minimized);
        QVERIFY(s.windowById(byHand)->minimized);
        QCOMPARE(s.focusedAppId(), u"a"_s);
    }

    void menusSayWhatCanBeDone()
    {
        Shell s;
        const auto item = [&](const QString &app, const QString &id) {
            for (const auto &m : s.appMenus(app))
                for (const auto &e : m.toMap()[u"items"_s].toList())
                    if (e.toMap()[u"id"_s] == id) return e.toMap();
            return QVariantMap();
        };
        const auto enabled = [&](const QString &id) { return item(u"a"_s, id)[u"enabled"_s].toBool(); };
        for (const auto &id : {u"close_window"_s, u"minimize"_s, u"zoom"_s, u"enter_fullscreen"_s, u"copy"_s, u"hide"_s, u"show_all"_s}) QVERIFY2(!enabled(id), qPrintable(id));
        QVERIFY(enabled(u"new_window"_s));

        const int one = s.openWindow(u"a"_s, u"One"_s), two = s.openWindow(u"a"_s, u"Two"_s);
        for (const auto &id : {u"close_window"_s, u"minimize"_s, u"zoom"_s, u"enter_fullscreen"_s, u"copy"_s, u"hide"_s}) QVERIFY2(enabled(id), qPrintable(id));
        QVERIFY(enabled(u"hide_others"_s));
        s.minimizeWindow(s.ids().first()); // that of Klara Files
        QVERIFY(!enabled(u"hide_others"_s));

        // The open windows are in the Window menu, the front one with a mark.
        const QString first = u"window:%1"_s.arg(one), second = u"window:%1"_s.arg(two);
        QCOMPARE(item(u"a"_s, first)[u"label"_s], u"One"_s);
        QVERIFY(!item(u"a"_s, first)[u"checked"_s].toBool() && item(u"a"_s, second)[u"checked"_s].toBool());
        s.minimizeWindow(one);
        s.performMenuAction(u"a"_s, first);
        QVERIFY(!s.windowById(one)->minimized);
        QCOMPARE(s.focusedWindowId(), one);

        s.toggleFullscreen(one);
        QCOMPARE(item(u"a"_s, u"enter_fullscreen"_s)[u"label"_s], u"Exit Full Screen"_s);
        QVERIFY(!enabled(u"minimize"_s) && !enabled(u"zoom"_s));
        s.toggleFullscreen(one);
        s.performMenuAction(u"a"_s, u"hide"_s);
        QVERIFY(enabled(u"show_all"_s) && !enabled(u"hide"_s));

        // An app knows more about its own.
        s.registerMenuState(u"b"_s, [](const QString &id) { return id == "undo"_L1 ? std::optional(MenuItemState{true, true, u"Undo Typing"_s}) : std::nullopt; });
        s.openWindow(u"b"_s);
        QCOMPARE(item(u"b"_s, u"undo"_s)[u"label"_s], u"Undo Typing"_s);
        QVERIFY(item(u"b"_s, u"undo"_s)[u"checked"_s].toBool());
        QCOMPARE(item(u"b"_s, u"redo"_s)[u"label"_s], u"Redo"_s);
    }

    void forceQuitDoesNotAsk()
    {
        Shell s;
        s.openWindow(u"a"_s);
        s.registerCloseGuard(u"a"_s, [](const QList<int> &) { return true; });
        s.quit(u"a"_s);
        QVERIFY(s.runs(u"a"_s));
        s.forceQuit(u"a"_s);
        QVERIFY(!s.runs(u"a"_s));
        QVERIFY(!s.topWindowOf(u"a"_s));
    }

    void aboutAndSettingsReachTheUi()
    {
        Shell s;
        QStringList asked;
        s.onAppAction = [&](const QString &app, const QString &action) { asked << app + u' ' + action; return true; };
        s.performMenuAction(kFilesAppId, u"about"_s);
        s.performMenuAction(kFilesAppId, u"settings"_s);
        QCOMPARE(asked, (QStringList{u"files about"_s, u"files settings"_s}));
        const auto settings = [&](const QString &id) {
            const auto menus = s.appById(id)->menus(); // clang 18 would not keep it for the loop
            for (const auto &e : menus.front().items)
                if (const auto *a = std::get_if<MenuAction>(&e); a && a->id == "settings"_L1) return true;
            return false;
        };
        QVERIFY(settings(kFilesAppId) && !settings(u"a"_s));
    }

    void launchingTakesAWhile()
    {
        Shell s;
        s.launch(u"a"_s);
        QVERIFY(s.runs(u"a"_s));
        QTRY_VERIFY(s.topWindowOf(u"a"_s));
    }
};

QTEST_GUILESS_MAIN(ShellTest)
#include "shell_test.moc"
