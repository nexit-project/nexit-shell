#include "core/simulated_shell.h"
#include "files/files_service.h"

#include <QAbstractItemModelTester>
#include <QTemporaryDir>
#include <QTest>

using namespace nexit;
using namespace Qt::StringLiterals;
using namespace std::chrono_literals;

namespace {

FileEntry entry(const QString &name, bool isDir = false, qint64 size = 0)
{
    FileEntry e;
    e.path = u"/d/"_s + name;
    e.name = name;
    e.isDir = isDir;
    e.size = size;
    return e;
}

QStringList names(const FileList &list)
{
    QStringList out;
    for (const auto &e : list) out << e.name;
    return out;
}

struct FakeDisks : DiskSource {
    QList<Volume> list;
    QString error;
    Answer<Result> ejecting;

    [[nodiscard]] QList<Volume> volumes() const override { return list; }
    Answer<Result> mount(const QString &device) override
    {
        const Answer<Result> a;
        a.give({error.isEmpty() ? root + u'/' + device : QString(), error});
        return a;
    }
    Answer<Result> eject(const QString &device) override { return ejecting; }
    QString root;
};

/// Klara Files with a home of its own.
struct Home {
    QTemporaryDir dir;
    SimulatedShell shell{demoCatalog(), demoPinned(), 0ms};
    FakeDisks disks;
    FilesService files;

    Home() : files(&shell, {dir.path(), at(u".config"_s), at(u"Trash"_s), {at(u"data"_s)}, &disks}) { disks.root = dir.path(); }
    QString at(const QString &name) const { return dir.path() + u'/' + name; }
    QString make(const QString &name, const QByteArray &text = "x") const
    {
        QDir().mkpath(FileOps::parentOf(at(name)));
        QFile f(at(name));
        if (!f.open(QIODevice::WriteOnly)) qFatal("cannot write");
        f.write(text);
        return at(name);
    }
    FilesWindow *open(const QString &name)
    {
        auto *w = files.windowFor(files.openFolder(at(name)));
        if (!QTest::qWaitFor([w] { return !w->loading(); })) qFatal("does not load");
        return w;
    }
    bool press(int key, Qt::KeyboardModifiers mods = {}, const QString &text = {}) { return files.handleKey(QKeyEvent(QEvent::KeyPress, key, mods, text)); }
};

} // namespace

class FilesTest : public QObject {
    Q_OBJECT

private slots:
    void order()
    {
        QVERIFY(naturalCompare(u"file 2"_s, u"File 10"_s) < 0);
        QVERIFY(naturalCompare(u"a"_s, u"a1"_s) < 0);
        QVERIFY(naturalCompare(u"a007"_s, u"a7"_s) == 0);
        const FileList list{entry(u"b10"_s, false, 1), entry(u"B2"_s, false, 3), entry(u"a"_s, false, 3)};
        QCOMPARE(names(sorted(list, FileSort::Name)), (QStringList{u"a"_s, u"B2"_s, u"b10"_s}));
        QCOMPARE(names(sorted(list, FileSort::Name, false)), (QStringList{u"b10"_s, u"B2"_s, u"a"_s}));
        QCOMPARE(names(sorted(list, FileSort::Size)), (QStringList{u"b10"_s, u"a"_s, u"B2"_s}));
    }

    void words()
    {
        QCOMPARE(formatSize(999), u"999 bytes"_s);
        QCOMPARE(formatSize(1500), u"1.5 KB"_s);
        QCOMPARE(formatSize(12'300'000), u"12 MB"_s);
        const QDateTime now({2026, 3, 12}, {20, 0});
        QCOMPARE(formatDate(QDateTime({2026, 3, 12}, {14, 5}), now), u"Today at 14:05"_s);
        QCOMPARE(formatDate(QDateTime({2026, 3, 11}, {9, 30}), now), u"Yesterday at 09:30"_s);
        QCOMPARE(formatDate(QDateTime({2026, 1, 2}, {9, 30}), now), u"2 Jan 2026 at 09:30"_s);
        QCOMPARE(formatDate({}, now), u"--"_s);
        QCOMPARE(entry(u"a.PNG"_s).kindText(), u"PNG image"_s);
        QCOMPARE(entry(u"Downloads"_s, true).iconName(), u"folder-download"_s);
        QCOMPARE(entry(u".bashrc"_s).iconName(), u"unknown"_s);
        QCOMPARE(entry(u"a.json"_s).iconName(), u"application-json"_s);
    }

    void selecting()
    {
        const FileList list{entry(u"a"_s), entry(u"b"_s), entry(u"c"_s), entry(u"d"_s)};
        Selection s;
        const auto now = [&] { return names(s.of(list)).join(QString()); };
        s.click(u"/d/b"_s, list);
        s.click(u"/d/d"_s, list, false, true);
        QCOMPARE(now(), u"bcd"_s);
        s.click(u"/d/a"_s, list, false, true); // from the same anchor
        QCOMPARE(now(), u"ab"_s);
        s.click(u"/d/a"_s, list, true);
        s.click(u"/d/d"_s, list, true);
        QCOMPARE(now(), u"bd"_s);
        QCOMPARE(s.step(list, -1), 2);
        QCOMPARE(now(), u"c"_s);
        QCOMPARE(s.step(list, 10), 3);
    }

    void aListKeepsWhatStays()
    {
        Selection s;
        EntryList list(s);
        const QAbstractItemModelTester tester(&list, QAbstractItemModelTester::FailureReportingMode::QtTest);
        int resets = 0;
        connect(&list, &EntryList::modelReset, this, [&] { ++resets; });
        const auto set = [&](const QString &letters) {
            FileList l;
            for (const QChar c : letters) l << entry(QString(c));
            list.set(l);
            QCOMPARE(names(list.entries()).join(QString()), letters);
        };
        set(u"bdf"_s);
        resets = 0;
        set(u"abcdefg"_s);
        set(u"aceg"_s);
        set(u"bcfg"_s);
        QCOMPARE(resets, 0);
        set(u"gfcb"_s); // another order
        QCOMPARE(resets, 1);
        set({});
        set({});
    }

    void grid()
    {
        const DesktopGrid g{{8, 44, 1000, 320}};
        QCOMPARE(g.rows(), 3);
        QCOMPARE(g.slot(0), QPointF(908, 44));
        QCOMPARE(g.slot(3), QPointF(808, 44));
        QCOMPARE(g.snap({870, 100}), QPointF(908, 148));
        QCOMPARE(g.snap({-500, -500}), g.slot(27));
        const FileList list{entry(u"a"_s), entry(u"b"_s), entry(u"c"_s)};
        QCOMPARE(g.layOut(list, {{u"/d/c"_s, g.slot(0)}}), (QList<QPointF>{g.slot(1), g.slot(2), g.slot(0)}));
    }

    void programsForFiles()
    {
        QTemporaryDir dir;
        QDir(dir.path()).mkdir(u"applications"_s);
        const auto app = [&](const QString &id, const QByteArray &more) {
            QFile f(dir.filePath(u"applications/"_s + id));
            QVERIFY(f.open(QIODevice::WriteOnly));
            f.write("[Desktop Entry]\nType=Application\nName=" + id.toUtf8() + "\n" + more);
        };
        app(u"text.desktop"_s, "Exec=sh \"two words\" --x=%% %F\nMimeType=text/plain;\n");
        app(u"python.desktop"_s, "Exec=sh %u\nMimeType=text/x-python;\n");
        app(u"gone.desktop"_s, "Exec=surely-not-installed %f\nMimeType=text/plain;\n");
        QList<QStringList> started;
        const auto start = [&](const QStringList &argv, const QString &) { return started << argv, true; };
        OpenWith open(dir.path(), {dir.path()}, start);
        const auto ids = [&](const QString &type) {
            QStringList out;
            for (const auto &a : open.appsFor(type)) out << a.id;
            return out;
        };
        QCOMPARE(ids(u"text/plain"_s), QStringList{u"text.desktop"_s});
        QCOMPARE(ids(u"text/x-python"_s), (QStringList{u"python.desktop"_s, u"text.desktop"_s}));
        open.setDefault(u"text/x-python"_s, u"text.desktop"_s);
        QCOMPARE(ids(u"text/x-python"_s).first(), u"text.desktop"_s);
        // Others read the same file.
        OpenWith again(dir.path(), {dir.path()}, start);
        QCOMPARE(again.appsFor(u"text/x-python"_s).first().id, u"text.desktop"_s);

        const auto apps = open.appsFor(u"text/x-python"_s);
        QVERIFY(open.open(apps[0], {u"/a b"_s, u"/c"_s}));
        QVERIFY(open.open(apps[1], {u"/a b"_s, u"/c"_s}));
        QCOMPARE(started, (QList<QStringList>{{u"sh"_s, u"two words"_s, u"--x=%"_s, u"/a b"_s, u"/c"_s}, {u"sh"_s, u"file:///a%20b"_s}, {u"sh"_s, u"file:///c"_s}}));
    }

    void placesOfTheUser()
    {
        QTemporaryDir dir;
        QFile f(dir.filePath(u"user-dirs.dirs"_s));
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write("# x\nXDG_DOCUMENTS_DIR=\"$HOME/Документи\"\nXDG_MUSIC_DIR=\"$HOME/\"\nXDG_VIDEOS_DIR=\"/v\"\n");
        f.close();
        const Places p(u"/trash"_s, u"/home/me"_s, dir.path());
        QCOMPARE(p.pathOf(Place::Documents), u"/home/me/Документи"_s);
        QCOMPARE(p.pathOf(Place::Music), u"/home/me/Music"_s);
        QCOMPARE(p.pathOf(Place::Videos), u"/v"_s);
        QCOMPARE(p.titleOf(u"/home/me/Документи"_s), u"Documents"_s);
        QCOMPARE(p.titleOf(u"/home/me/x"_s), u"x"_s);
    }

    void aWindowGoesAndComesBack()
    {
        Home h;
        h.make(u"a/b/c.txt"_s);
        auto *w = h.open(u"a"_s);
        QCOMPARE(h.shell.focusedWindow()->title, u"a"_s);
        w->go(h.at(u"a/b"_s));
        QTRY_COMPARE(w->entries()->count(), 1);
        QTRY_COMPARE(h.shell.focusedWindow()->title, u"b"_s);
        QVERIFY(w->canGoBack() && !w->canGoForward());
        w->goBack();
        QTRY_COMPARE(names(w->selected()), QStringList{u"b"_s});
        w->goForward();
        QCOMPARE(w->path(), h.at(u"a/b"_s));
        w->goUp();
        QCOMPARE(w->path(), h.at(u"a"_s));
        QVERIFY(!w->canGoForward());
        QCOMPARE(w->crumbs().first().toMap()[u"title"_s].toString(), u"Computer"_s);
    }

    void newFilesAppearByThemselves()
    {
        Home h;
        h.make(u"a/1"_s);
        h.make(u"a/.hidden"_s);
        auto *w = h.open(u"a"_s);
        QCOMPARE(w->entries()->count(), 1);
        h.make(u"a/2"_s);
        QTRY_COMPARE(w->entries()->count(), 2);
        w->toggleHidden();
        QTRY_COMPARE(w->entries()->count(), 3);
        QFile::remove(h.at(u"a/1"_s));
        QTRY_COMPARE(w->entries()->count(), 2);
    }

    void columns()
    {
        Home h;
        h.make(u"a/b/c/d.txt"_s);
        h.make(u"a/x.txt"_s);
        auto *w = h.open(u"a"_s);
        w->setView(FilesWindow::Columns);
        w->arrow(0, 1);
        QCOMPARE(w->columns()->count(), 2);
        QTRY_COMPARE(w->columns()->columns[1]->entries()->count(), 1);
        w->arrow(1, 0);
        QCOMPARE(w->columns()->count(), 3);
        QCOMPARE(names(w->selected()), QStringList{u"c"_s});
        QVERIFY(w->columns()->columns[1]->active);
        w->arrow(-1, 0);
        QCOMPARE(names(w->selected()), QStringList{u"b"_s});
        QCOMPARE(w->columns()->count(), 2);
        w->arrow(0, 1);
        QCOMPARE(w->columns()->count(), 1);
        QCOMPARE(w->shown().value<FileEntry>().name, u"x.txt"_s);
    }

    void searching()
    {
        Home h;
        h.make(u"a/b/find me.txt"_s);
        h.make(u"a/Findling"_s);
        h.make(u"a/other"_s);
        auto *w = h.open(u"a"_s);
        w->search(u"FIND"_s);
        QTRY_COMPARE(names(w->entries()->entries()), (QStringList{u"find me.txt"_s, u"Findling"_s}));
        QTRY_VERIFY(!w->property("searching").toBool());
        QVERIFY(h.press(Qt::Key_Escape));
        QCOMPARE(w->entries()->count(), 3);
    }

    void trashAndUndo()
    {
        Home h;
        const QString a = h.make(u"a/1.txt"_s);
        auto *w = h.open(u"a"_s);
        w->selectAll();
        QVERIFY(h.press(Qt::Key_Delete));
        QTRY_VERIFY(!FileOps::exists(a) && h.files.trashFull());
        QTRY_COMPARE(w->entries()->count(), 0);
        QTest::qWait(50);
        h.press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_VERIFY(FileOps::exists(a) && !h.files.trashFull());
        QTRY_COMPARE(names(w->selected()), QStringList{u"1.txt"_s});
        h.press(Qt::Key_Z, Qt::ControlModifier | Qt::ShiftModifier);
        QTRY_VERIFY(!FileOps::exists(a));
    }

    void renaming()
    {
        Home h;
        const QString a = h.make(u"a/1.txt"_s);
        h.make(u"a/2.txt"_s);
        auto *w = h.open(u"a"_s);
        w->click(a, -1);
        h.press(Qt::Key_Return);
        QCOMPARE(w->renaming(), a);
        QVERIFY(!h.files.rename(a, u"2.txt"_s));
        QVERIFY(h.files.asking() && h.shell.shellTakesKeyboard());
        h.press(Qt::Key_Return);
        QVERIFY(!h.files.asking() && !h.shell.shellTakesKeyboard());
        QVERIFY(h.files.rename(a, u" 3.txt "_s));
        QTRY_COMPARE(names(w->selected()), QStringList{u"3.txt"_s});
    }

    void aNewFolderIsNamedAtOnce()
    {
        Home h;
        h.make(u"a/1"_s);
        auto *w = h.open(u"a"_s);
        h.press(Qt::Key_N, Qt::ControlModifier | Qt::ShiftModifier);
        QTRY_COMPARE(w->renaming(), h.at(u"a/untitled folder"_s));
        w->endRename();
        h.press(Qt::Key_Z, Qt::ControlModifier);
        QTRY_VERIFY(!FileOps::exists(h.at(u"a/untitled folder"_s)));
    }

    void movingAsksAndCanBeUndone()
    {
        Home h;
        const QString a = h.make(u"a/1.txt"_s, "new");
        h.make(u"b/1.txt"_s, "old");
        QVERIFY(!h.files.accepts({h.at(u"a"_s)}, h.at(u"a"_s)) && !h.files.accepts({h.at(u"a"_s)}, h.at(u"a/x"_s)));
        QVERIFY(h.files.accepts({a}, h.at(u"b"_s)));
        h.files.drop({a}, h.at(u"b"_s), false);
        QTRY_VERIFY(h.files.asking());
        h.files.answer(1); // Keep Both
        QTRY_VERIFY(FileOps::exists(h.at(u"b/1 2.txt"_s)) && !FileOps::exists(a));
        QTest::qWait(50);
        h.files.handleMenu(u"undo"_s);
        QTRY_VERIFY(FileOps::exists(a) && !FileOps::exists(h.at(u"b/1 2.txt"_s)));
        QTest::qWait(50);
        h.files.drop({a}, h.at(u"b"_s), true); // Alt
        QTRY_VERIFY(h.files.asking());
        h.press(Qt::Key_Escape); // Stop
        QVERIFY(FileOps::exists(a));
    }

    void cutAndPaste()
    {
        Home h;
        const QString a = h.make(u"a/1.txt"_s);
        h.make(u"b/x"_s);
        auto *w = h.open(u"a"_s);
        w->selectAll();
        h.press(Qt::Key_C, Qt::ControlModifier);
        h.press(Qt::Key_V, Qt::ControlModifier);
        QTRY_VERIFY(FileOps::exists(h.at(u"a/1 copy.txt"_s)));
        QTRY_COMPARE(names(w->selected()), QStringList{u"1 copy.txt"_s}); // the copy is selected once it is done
        w->click(a, -1);
        h.press(Qt::Key_X, Qt::ControlModifier);
        h.open(u"b"_s);
        h.press(Qt::Key_V, Qt::ControlModifier);
        QTRY_VERIFY(FileOps::exists(h.at(u"b/1.txt"_s)) && !FileOps::exists(a));
    }

    void deletingAsksFirst()
    {
        Home h;
        const QString a = h.make(u"a/1.txt"_s);
        h.open(u"a"_s)->selectAll();
        h.press(Qt::Key_Delete, Qt::ShiftModifier);
        QVERIFY(h.files.asking());
        h.press(Qt::Key_Escape);
        QVERIFY(FileOps::exists(a));
        h.press(Qt::Key_Delete, Qt::ShiftModifier);
        h.press(Qt::Key_Return);
        QTRY_VERIFY(!FileOps::exists(a));
        QVERIFY(h.files.ops().trashIsEmpty());
    }

    void keysOfTheDesktop()
    {
        Home h;
        h.make(u"Desktop/one.txt"_s);
        h.make(u"Desktop/other.txt"_s);
        h.files.desktop()->reload();
        QTRY_COMPARE(h.files.desktop()->count(), 2);
        h.open(u"Desktop"_s);
        h.files.activateDesktop();
        QVERIFY(!h.files.activeWindow());
        h.press(Qt::Key_O, {}, u"o"_s);
        h.press(Qt::Key_T, {}, u"t"_s);
        QCOMPARE(names(h.files.desktop()->selected()), QStringList{u"other.txt"_s});
        h.press(Qt::Key_Space);
        QCOMPARE(h.files.preview()[u"count"_s].toInt(), 2);
        h.press(Qt::Key_Right);
        QCOMPARE(names(h.files.desktop()->selected()), QStringList{u"one.txt"_s});
        h.press(Qt::Key_Escape);
        QVERIFY(h.files.preview().isEmpty());
        // A press in the window gives it the keys back.
        h.files.activateWindow(h.shell.windows().front().id);
        QVERIFY(h.files.activeWindow());
        h.files.activateDesktop();
        // Turning to a window ends it.
        h.shell.launch(kSettingsAppId);
        QTRY_VERIFY(!h.files.property("desktopActive").toBool());
    }

    void closingAWindowLetsItGo()
    {
        Home h;
        const int id = h.files.openFolder(h.dir.path());
        QPointer w = h.files.windowFor(id);
        h.files.release(id); // still open
        QVERIFY(h.files.windowFor(id));
        QVERIFY(h.press(Qt::Key_W, Qt::ControlModifier));
        h.files.release(id);
        QTRY_VERIFY(!w);
        QTest::qWait(50);
    }

    void menusFollowTheSelection()
    {
        Home h;
        h.make(u"d/one.txt"_s);
        auto *w = h.open(u"d"_s);
        const auto state = [&](const QString &id) { return h.files.menuState(id).value_or(MenuItemState{}); };
        QVERIFY(!state(u"rename"_s).enabled && !state(u"copy"_s).enabled && !state(u"undo"_s).enabled && !state(u"go_back"_s).enabled);
        QVERIFY(state(u"new_folder"_s).enabled && state(u"go_parent"_s).enabled && !state(u"arrange_icons"_s).enabled);
        w->select({h.at(u"d/one.txt"_s)});
        QVERIFY(state(u"rename"_s).enabled && state(u"move_to_trash"_s).enabled && !state(u"restore_from_trash"_s).enabled);
        h.files.handleMenu(u"copy"_s);
        QCOMPARE(state(u"paste"_s).label, u"Paste Item"_s);
        h.files.handleMenu(u"view_list"_s);
        QVERIFY(state(u"view_list"_s).checked && !state(u"view_icons"_s).checked);
        QCOMPARE(state(u"toggle_sidebar"_s).label, u"Hide Sidebar"_s);
        h.files.handleMenu(u"toggle_sidebar"_s);
        QCOMPARE(state(u"toggle_sidebar"_s).label, u"Show Sidebar"_s);
        h.files.handleMenu(u"duplicate"_s);
        QTRY_COMPARE(state(u"undo"_s).label, u"Undo Duplicate"_s);
        h.files.handleMenu(u"go_home"_s);
        QVERIFY(state(u"go_back"_s).enabled && !state(u"go_forward"_s).enabled);
    }

    void disksComeAndGo()
    {
        Home h;
        h.make(u"da0p1/x"_s);
        h.make(u"da0p2/y"_s);
        const auto locations = [&] { return h.files.sidebar().last().toMap()[u"items"_s].toList(); };
        // The host may have some of its own.
        const auto ours = [](const QVariantList &rows) { return std::ranges::count_if(rows, [](const QVariant &r) { return !r.toMap()[u"device"_s].toString().isEmpty(); }); };
        h.disks.list = {{u"Stick"_s, {}, u"da0p1"_s, u"da0"_s, true}, {u"More"_s, h.at(u"da0p2"_s), u"da0p2"_s, u"da0"_s, true}};
        emit h.disks.changed();
        QCOMPARE(ours(locations()), 2);
        QCOMPARE(ours(h.files.chooserSidebar().last().toMap()[u"items"_s].toList()), 1);
        auto *w = h.open(u"da0p2"_s);
        QCOMPARE(w->title(), u"More"_s);

        h.files.openVolume(u"da0p1"_s, w); // mounts it first
        QCOMPARE(w->path(), h.at(u"da0p1"_s));
        h.disks.list[0].path = h.at(u"da0p1"_s);
        emit h.disks.changed();
        auto *other = h.open(u"da0p2"_s);
        h.files.eject(u"da0p1"_s); // both are on it
        QCOMPARE(w->path(), h.dir.path());
        QCOMPARE(other->path(), h.dir.path());
        h.disks.ejecting.give({{}, u"busy"_s});
        QCOMPARE(h.files.dialog()[u"message"_s].toString(), u"busy"_s);
        h.files.answer(0);

        w->go(h.at(u"da0p2"_s));
        h.disks.list.clear(); // unplugged
        emit h.disks.changed();
        QCOMPARE(w->path(), h.dir.path());
        QCOMPARE(ours(locations()), 0);
    }

    void patterns()
    {
        const auto m = [](const QString &glob, const QString &name) { return FileFilter{{}, {glob}, {}}.matches(name); };
        QVERIFY(m(u"*.png"_s, u"X.PNG"_s));
        QVERIFY(!m(u"*.png"_s, u"xpng"_s));
        QVERIFY(m(u"*.[jJ][pP]g"_s, u"a.jpg"_s));
        QVERIFY(m(u"?.tx[!a]"_s, u"a.txt"_s));
        QVERIFY(m(u"a["_s, u"a["_s));
        QVERIFY(m(u"*"_s, u".x"_s));
    }

    void choosingFiles()
    {
        Home h;
        for (const auto *f : {"a.png", "B.JPG", "notes.txt", ".secret", "Work/x"}) h.make(u"Documents/"_s + QLatin1String(f));
        const QString docs = h.at(u"Documents"_s);
        const auto shown = [](ChooserSession *s) { return names(s->files()->entries()->entries()); };
        std::optional<ChooserResult> got;
        int answers = 0;
        const auto wait = [&](ChooserSession *s) {
            [](Answer<std::optional<ChooserResult>> a, auto &got, int &answers) -> Task<> {
                got = co_await a;
                ++answers;
            }(s->answer(), got, answers).detach();
        };
        auto *s = h.files.choose({.appId = u"e"_s, .filters = {{u"Images"_s, {u"*.png"_s}, {u"image/jpeg"_s}}, {u"All"_s, {u"*"_s}, {}}}, .folder = docs});
        wait(s);
        QVERIFY(h.shell.shellTakesKeyboard());
        QTRY_COMPARE(shown(s), (QStringList{u"a.png"_s, u"B.JPG"_s, u"Work"_s}));
        s->setFilter(1);
        QCOMPARE(shown(s).size(), 4);
        QVERIFY(!s->canAccept());
        s->files()->click(docs + u"/a.png"_s, -1);
        s->files()->click(docs + u"/notes.txt"_s, -1, true); // only one is wanted
        s->accept();
        QCOMPARE(got->paths, QStringList{docs + u"/notes.txt"_s});
        QCOMPARE(got->filter, 1);
        QVERIFY(!h.files.chooser() && !h.shell.shellTakesKeyboard());

        // A folder: the one shown, or the one selected. It begins where the program was.
        wait(s = h.files.choose({.kind = ChooserRequest::OpenFolder, .appId = u"e"_s}));
        QTRY_COMPARE(shown(s), QStringList{u"Work"_s});
        s->files()->click(docs + u"/Work"_s, -1);
        s->accept();
        QCOMPARE(got->paths, QStringList{docs + u"/Work"_s});
        wait(s = h.files.choose({.kind = ChooserRequest::OpenFolder, .folder = docs}));
        s->accept();
        QCOMPARE(got->paths, QStringList{docs});

        // Keys: into a folder, and away.
        wait(s = h.files.choose({.folder = docs}));
        QTRY_COMPARE(shown(s).size(), 4);
        QVERIFY(h.press(Qt::Key_W, {}, u"w"_s) && h.press(Qt::Key_Return));
        QCOMPARE(s->files()->path(), docs + u"/Work"_s);
        QVERIFY(h.press(Qt::Key_Escape));
        QVERIFY(!got);
        QCOMPARE(answers, 4);
    }

    void choosingWhereToSave()
    {
        Home h;
        const QString docs = FileOps::parentOf(h.make(u"Documents/notes.txt"_s));
        auto *s = h.files.choose({.kind = ChooserRequest::SaveFile, .folder = docs, .name = u"notes.txt"_s});
        std::optional<ChooserResult> got;
        [](Answer<std::optional<ChooserResult>> a, auto &got) -> Task<> { got = co_await a; }(s->answer(), got).detach();
        s->accept();
        QVERIFY(h.files.asking());
        h.files.answer(0);
        QVERIFY(h.files.chooser() == s);
        s->setProperty("name", u"../x"_s);
        s->accept();
        QVERIFY(h.files.asking());
        h.files.answer(0);
        s->setProperty("name", u"notes.txt"_s);
        s->accept();
        h.files.answer(1);
        QCOMPARE(got->paths, QStringList{docs + u"/notes.txt"_s});

        s = h.files.choose({.kind = ChooserRequest::SaveFiles, .folder = docs, .names = {u"notes.txt"_s, u"new.txt"_s, u"new.txt"_s}});
        [](Answer<std::optional<ChooserResult>> a, auto &got) -> Task<> { got = co_await a; }(s->answer(), got).detach();
        s->accept();
        QCOMPARE(got->paths, (QStringList{docs + u"/notes 2.txt"_s, docs + u"/new.txt"_s, docs + u"/new 2.txt"_s}));

        // One waits for the other.
        auto *first = h.files.choose({.title = u"one"_s}), *second = h.files.choose({.title = u"two"_s});
        QCOMPARE(h.files.chooser()->title(), u"one"_s);
        first->cancel();
        QVERIFY(h.files.chooser() == second);
        second->cancel();
        QVERIFY(!h.files.chooser());
    }

    void looksAsChosen()
    {
        QTemporaryDir dir;
        QFile f(dir.filePath(u"files.json"_s));
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write(R"({"view":"columns","sort":"modified","show_hidden":true})");
        f.close();
        const auto look = FilesWindow::Look::read(f.fileName());
        QVERIFY(look.view == FilesWindow::Columns && look.sort == FilesWindow::Modified && look.hidden);
        QVERIFY(FilesWindow::Look::read(dir.filePath(u"none"_s)).view == FilesWindow::Icons);
    }
};

QTEST_MAIN(FilesTest)
#include "files_test.moc"
