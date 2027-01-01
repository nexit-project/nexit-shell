#include "ui/wallpapers.h"

#include <QFile>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

using namespace nexit;
using namespace Qt::StringLiterals;

class WallpapersTest : public QObject {
    Q_OBJECT

private slots:
    void namedAfterWhoTookThem()
    {
        QTemporaryDir dir;
        for (const auto *f : {"markus-spiske-VrwbS6lCTpY-unsplash.jpg", "markus-spiske-hpt8vCxXtSo-unsplash.jpg", "my_dog.PNG", "notes.txt"}) {
            QFile file(dir.filePath(QLatin1String(f)));
            QVERIFY(file.open(QIODevice::WriteOnly));
        }
        const Wallpapers w({dir.filePath(u"none"_s), dir.path()}, dir.filePath(u"c.json"_s));
        QStringList names;
        for (const auto &c : w.choices()) names << c.name;
        QCOMPARE(names, (QStringList{u"Markus Spiske"_s, u"Markus Spiske 2"_s, u"My Dog"_s}));
        QVERIFY(!Wallpapers({}, {}).current());
    }

    void theChoiceIsRemembered()
    {
        QTemporaryDir dir;
        QImage white(32, 20, QImage::Format_RGB32), black = white;
        white.fill(Qt::white);
        black.fill(Qt::black);
        QDir(dir.path()).mkpath(u"w"_s);
        QVERIFY(black.save(dir.filePath(u"w/a.png"_s)) && black.save(dir.filePath(u"w/b.png"_s)) && white.save(dir.filePath(u"own.png"_s)));
        const QString config = dir.filePath(u"c/appearance.json"_s), own = dir.filePath(u"own.png"_s);
        {
            Wallpapers w({dir.filePath(u"w"_s)}, config);
            QSignalSpy changed(&w, &Wallpapers::changed);
            QCOMPARE(w.current()->id, u"a.png"_s);
            w.choose(u"b.png"_s);
            w.choose(u"gone.png"_s);
            QCOMPARE(w.current()->name, u"B"_s);
            QVERIFY(w.darkAbove());
            w.choose(own);
            QVERIFY(!w.darkAbove());
            QCOMPARE(changed.count(), 2);
        }
        QCOMPARE(Wallpapers({dir.filePath(u"w"_s)}, config).current()->file, own);
        QFile::remove(own);
        QCOMPARE(Wallpapers({dir.filePath(u"w"_s)}, config).current()->id, u"a.png"_s);
    }

    void onlyWhatShowsAtTheTopCounts()
    {
        // 16 wide, 40 high: rows 15 to 25 show. White above them, black in them.
        QImage p(16, 40, QImage::Format_RGB32);
        p.fill(Qt::black);
        for (int y = 0; y < 15; ++y)
            for (int x = 0; x < 16; ++x) p.setPixel(x, y, 0xffffffff);
        QVERIFY(Wallpapers::isDarkAbove(p));
        QVERIFY(!Wallpapers::isDarkAbove(p.copy(0, 0, 16, 10)));
    }
};

QTEST_MAIN(WallpapersTest)
#include "wallpapers_test.moc"
