#include "files/file_ops.h"

#include <QFileInfo>
#include <QDir>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QTest>

using namespace nexit;
using namespace Qt::StringLiterals;

/// Waits for a task; its result or its error.
template<class T> T finish(Task<T> task)
{
    while (!task.done()) QCoreApplication::processEvents(QEventLoop::WaitForMoreEvents, 50);
    return detail::Wait<T>(task.operator co_await()).await_resume();
}

class FileOpsTest : public QObject {
    Q_OBJECT
    std::unique_ptr<QTemporaryDir> m_dir;
    std::unique_ptr<FileOps> m_ops;

    QString at(const QString &name) const { return m_dir->path() + u'/' + name; }
    QString make(const QString &name, const QByteArray &text = "x")
    {
        QDir().mkpath(FileOps::parentOf(at(name)));
        QFile f(at(name));
        if (!f.open(QIODevice::WriteOnly)) qFatal("cannot write");
        f.write(text);
        return at(name);
    }
    static QByteArray read(const QString &path)
    {
        QFile f(path);
        return f.open(QIODevice::ReadOnly) ? f.readAll() : QByteArray("(none)");
    }
    static FileOps::OnConflict always(Conflict c, int *asked = nullptr, bool all = false)
    {
        return [=](const QString &, bool) -> Task<ConflictAnswer> {
            if (asked) ++*asked;
            co_return ConflictAnswer{c, all};
        };
    }

private slots:
    void init()
    {
        m_dir = std::make_unique<QTemporaryDir>();
        m_ops = std::make_unique<FileOps>(at(u"Trash"_s));
        QDir(m_dir->path()).mkdir(u"to"_s);
    }

    void names()
    {
        QCOMPARE(FileOps::splitExtension(u"a.final.jpg"_s), std::pair(u"a.final"_s, u".jpg"_s));
        QCOMPARE(FileOps::splitExtension(u".bashrc"_s), std::pair(u".bashrc"_s, QString()));
        QCOMPARE(FileOps::splitExtension(u"v1.2"_s, true), std::pair(u"v1.2"_s, QString()));
        make(u"a.txt"_s);
        QCOMPARE(FileOps::uniqueName(m_dir->path(), u"b.txt"_s), u"b.txt"_s);
        QCOMPARE(FileOps::uniqueName(m_dir->path(), u"a.txt"_s), u"a 2.txt"_s);
        QCOMPARE(FileOps::uniqueName(m_dir->path(), u"a.txt"_s, false, true), u"a copy.txt"_s);
        make(u"a copy.txt"_s);
        QCOMPARE(FileOps::uniqueName(m_dir->path(), u"a.txt"_s, false, true), u"a copy 2.txt"_s);
        QVERIFY(FileOps::nameProblem(u"fine"_s).isEmpty());
        for (const auto &bad : {u""_s, u"  "_s, u"a/b"_s, u".."_s, QString(300, u'x')}) QVERIFY(!FileOps::nameProblem(bad).isEmpty());
        QCOMPARE(FileOps::parentOf(u"/a"_s), u"/"_s);
        QCOMPARE(FileOps::parentOf(u"/a/b"_s), u"/a"_s);
        QCOMPARE(FileOps::nameOf(u"/a/b/"_s), u"b"_s);
    }

    void makingAndRenaming()
    {
        QCOMPARE(m_ops->newFolder(m_dir->path()), at(u"untitled folder"_s));
        QCOMPARE(m_ops->newFolder(m_dir->path()), at(u"untitled folder 2"_s));
        QCOMPARE(m_ops->newFile(m_dir->path()), at(u"untitled.txt"_s));
        QCOMPARE(m_ops->rename(at(u"untitled.txt"_s), u"b.txt"_s), at(u"b.txt"_s));
        make(u"c.txt"_s, "c");
        QVERIFY_THROWS_EXCEPTION(FileError, m_ops->rename(at(u"b.txt"_s), u"c.txt"_s));
        QCOMPARE(read(at(u"c.txt"_s)), "c"_ba);
    }

    void copyingKeepsWhatIsThere()
    {
        make(u"a/deep/x.txt"_s, "deep");
        QFile::link(u"deep/x.txt"_s, at(u"a/link"_s));
        finish(m_ops->copy({at(u"a"_s)}, at(u"to"_s)));
        QCOMPARE(read(at(u"to/a/deep/x.txt"_s)), "deep"_ba);
        QVERIFY(QFileInfo(at(u"to/a/link"_s)).isSymLink());
        QVERIFY(FileOps::exists(at(u"a/deep/x.txt"_s)));
    }

    void conflicts()
    {
        const QString a = make(u"a.txt"_s, "new");
        make(u"to/a.txt"_s, "old");
        QCOMPARE(finish(m_ops->copy({a}, at(u"to"_s), always(Conflict::Skip))).size(), 0);
        QCOMPARE(finish(m_ops->copy({a}, at(u"to"_s), always(Conflict::KeepBoth))).first().to, at(u"to/a 2.txt"_s));
        QCOMPARE(read(at(u"to/a.txt"_s)), "old"_ba);
        finish(m_ops->move({a}, at(u"to"_s), always(Conflict::Replace)));
        QCOMPARE(read(at(u"to/a.txt"_s)), "new"_ba);
        QVERIFY(!FileOps::exists(a));
        QCOMPARE(QDir(at(u"to"_s)).entryList(QDir::AllEntries | QDir::Hidden | QDir::NoDotAndDotDot).size(), 2);
    }

    void anAnswerForAll()
    {
        QStringList all;
        for (const auto &n : {u"1"_s, u"2"_s, u"3"_s}) {
            all << make(n);
            make(u"to/"_s + n);
        }
        int asked = 0;
        QCOMPARE(finish(m_ops->copy(all, at(u"to"_s), always(Conflict::KeepBoth, &asked, true))).size(), 3);
        QCOMPARE(asked, 1);
        QCOMPARE(finish(m_ops->copy(all, at(u"to"_s), always(Conflict::Stop))).size(), 0);
    }

    void aFolderNotIntoItself()
    {
        make(u"a/b/x"_s);
        QVERIFY_THROWS_EXCEPTION(FileError, finish(m_ops->move({at(u"a"_s)}, at(u"a/b"_s))));
        QVERIFY(FileOps::exists(at(u"a/b/x"_s)));
        // Where it is already: nothing happens.
        QCOMPARE(finish(m_ops->move({at(u"a"_s)}, m_dir->path())).size(), 0);
    }

    void duplicating()
    {
        make(u"a.txt"_s, "1");
        QCOMPARE(finish(m_ops->duplicate({at(u"a.txt"_s)})).first().to, at(u"a copy.txt"_s));
        QCOMPARE(read(at(u"a copy.txt"_s)), "1"_ba);
    }

    void trash()
    {
        const QString a = make(u"a ж%.txt"_s, "1");
        auto records = finish(m_ops->trash({a}));
        QCOMPARE(records.size(), 1);
        QVERIFY(!FileOps::exists(a) && !m_ops->trashIsEmpty());
        const auto info = read(records.first().info);
        QVERIFY(info.startsWith("[Trash Info]\nPath=/") && info.contains("%25.txt") && info.contains("DeletionDate="));
        QCOMPARE(m_ops->recordOf(records.first().trashed)->original, a);
        // Another one of the same name.
        make(u"a ж%.txt"_s, "2");
        records << finish(m_ops->trash({a}));
        QVERIFY(records[0].trashed != records[1].trashed);
        // Both come back.
        QCOMPARE(finish(m_ops->putBack(records)).size(), 2);
        QCOMPARE(read(a), "1"_ba);
        QCOMPARE(read(at(u"a ж% 2.txt"_s)), "2"_ba);
        QVERIFY(m_ops->trashIsEmpty() && QDir(m_ops->trashInfo()).isEmpty());
        finish(m_ops->trash({a}));
        finish(m_ops->emptyTrash());
        QVERIFY(m_ops->trashIsEmpty() && QDir(m_ops->trashInfo()).isEmpty());
    }

    void deletingLeavesTheTargetOfALink()
    {
        make(u"a/x"_s);
        m_ops->link(at(u"a"_s), at(u"l"_s));
        finish(m_ops->deleteForever({at(u"l"_s)}));
        QVERIFY(!FileOps::exists(at(u"l"_s)) && FileOps::exists(at(u"a/x"_s)));
    }

    void archives()
    {
        QVERIFY(FileOps::isArchive(u"a.TAR.gz"_s) && !FileOps::isArchive(u"a.txt"_s));
        if (QStandardPaths::findExecutable(u"zip"_s).isEmpty() || QStandardPaths::findExecutable(u"unzip"_s).isEmpty()) QSKIP("no zip here");
        make(u"a/x.txt"_s, "1");
        make(u"b.txt"_s, "2");
        const QString one = finish(m_ops->compress({at(u"a"_s)}));
        QCOMPARE(one, at(u"a.zip"_s));
        QCOMPARE(finish(m_ops->extract(one)), at(u"a 2"_s)); // the only folder in it
        QCOMPARE(read(at(u"a 2/x.txt"_s)), "1"_ba);
        const QString two = finish(m_ops->compress({at(u"a"_s), at(u"b.txt"_s)}));
        QCOMPARE(two, at(u"Archive.zip"_s));
        QCOMPARE(finish(m_ops->extract(two)), at(u"Archive"_s));
        QCOMPARE(read(at(u"Archive/b.txt"_s)), "2"_ba);
        make(u"bad.zip"_s, "no");
        QVERIFY_THROWS_EXCEPTION(FileError, finish(m_ops->extract(at(u"bad.zip"_s))));
        QVERIFY(!FileOps::exists(at(u"bad"_s)));
    }

    void aTaskOfNobodyIsDropped()
    {
        auto owner = std::make_unique<QObject>();
        bool went = false;
        [](QObject *o, bool *went) -> Task<> {
            co_await Background(o, [] {});
            *went = true;
        }(owner.get(), &went).detach();
        owner.reset();
        QTest::qWait(50);
        QVERIFY(!went);
    }
};

QTEST_GUILESS_MAIN(FileOpsTest)
#include "file_ops_test.moc"
