#include "core/simulated_shell.h"
#include "ui/dock_model.h"

#include <QTest>

using namespace nexit;
using namespace Qt::StringLiterals;
using namespace std::chrono_literals;

/// A Dock of six apps with the pointer in it.
struct Bar {
    SimulatedShell shell{[] {
        std::vector<AppEntry> apps;
        for (const auto &id : {kFilesAppId, u"a"_s, u"b"_s, u"c"_s, u"d"_s, u"e"_s}) {
            auto &app = apps.emplace_back();
            app.id = app.name = id;
            app.persistent = id == kFilesAppId;
        }
        return apps;
    }(), {kFilesAppId, u"a"_s, u"b"_s, u"c"_s, u"d"_s, u"e"_s}, 0ms};
    DockModel dock;

    Bar()
    {
        dock.setShell(&shell);
        dock.setAvailableWidth(1200);
    }
    /// The middle of a pinned icon at rest.
    static double middle(int index)
    {
        const DockMetrics m;
        return (index + 0.5) * (m.iconSize + m.gap);
    }
    void drag(const QString &id, double from, double to)
    {
        dock.setHover(1);
        for (int i = 1; i <= 20; ++i) {
            const double x = from + (to - from) * i / 20;
            dock.setPointerX(x);
            dock.dragTo(id, x);
        }
    }
};

class DockTest : public QObject {
    Q_OBJECT

private slots:
    void draggingRightPutsTheIconWhereItIsDropped()
    {
        Bar b;
        b.drag(u"a"_s, Bar::middle(1), Bar::middle(3) + 20);
        QCOMPARE(b.shell.pinnedAppIds(), (QStringList{kFilesAppId, u"b"_s, u"c"_s, u"a"_s, u"d"_s, u"e"_s}));
    }

    void foldersAndTrashAreForKlaraFiles()
    {
        Bar b;
        QStringList wanted;
        connect(&b.dock, &DockModel::filesWanted, this, [&](const QString &name) { wanted << name; });
        b.dock.tap(u"folder:downloads"_s);
        b.dock.tap(u"trash"_s);
        b.dock.menuAction(u"app:a"_s, u"show_in_files"_s);
        QCOMPARE(wanted, (QStringList{u"open_downloads"_s, u"open_trash"_s, u"open_applications"_s}));
        const auto empty = [&] { return b.dock.menuFor(u"trash"_s).last().toMap()[u"enabled"_s].toBool(); };
        QVERIFY(!empty());
        b.dock.setTrashFull(true);
        QVERIFY(empty());
    }

    void draggingLeftDoesToo()
    {
        Bar b;
        b.drag(u"d"_s, Bar::middle(4), Bar::middle(2) - 20);
        QCOMPARE(b.shell.pinnedAppIds(), (QStringList{kFilesAppId, u"a"_s, u"d"_s, u"b"_s, u"c"_s, u"e"_s}));
    }

    void restingThePointerMovesNothingMore()
    {
        Bar b;
        const double to = Bar::middle(3) + 20;
        b.drag(u"a"_s, Bar::middle(1), to);
        const auto before = b.shell.pinnedAppIds();
        for (int i = 0; i < 10; ++i) b.dock.dragTo(u"a"_s, to);
        QCOMPARE(b.shell.pinnedAppIds(), before);
    }
};

QTEST_MAIN(DockTest)
#include "dock_test.moc"
