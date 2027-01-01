#include "core/simulated_shell.h"
#include "search/clipboard_history.h"
#include "search/search.h"

#include <QClipboard>
#include <QGuiApplication>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

using namespace nexit;
using namespace Qt::StringLiterals;
using namespace std::chrono_literals;

namespace {
std::vector<AppEntry> apps()
{
    return {{.id = kFilesAppId, .name = u"Files"_s, .persistent = true}, {.id = u"cal"_s, .name = u"Calendar"_s}, {.id = u"b"_s, .name = u"Local Notes"_s}};
}
QStringList namesOf(const QVariantList &found)
{
    QStringList out;
    for (const auto &f : found) out << f.toMap()[u"name"_s].toString();
    return out;
}
} // namespace

class SearchTest : public QObject {
    Q_OBJECT
    QTemporaryDir m_dir;
    void put(const QString &path)
    {
        const QString all = m_dir.filePath(u"home/"_s + path);
        QDir().mkpath(QFileInfo(all).path());
        QFile f(all);
        QVERIFY(f.open(QIODevice::WriteOnly));
    }

private slots:
    void initTestCase()
    {
        for (const auto &p : {u"Work/deep/calm.txt"_s, u"calls.pdf"_s, u".calhidden"_s, u"node_modules/cal.js"_s, u"cal.txt~"_s, u"Photos/my cal.png"_s, u"Photos/vocal.mp3"_s}) put(p);
        QFile::link(m_dir.filePath(u"home"_s), m_dir.filePath(u"home/caloop"_s));
    }

    void finds()
    {
        SimulatedShell shell(apps(), {}, 1ms);
        Search s(&shell, m_dir.filePath(u"home"_s));
        s.settings = {{u"dark"_s, u"Dark Mode"_s, {}, u"calm theme"_s}};
        QSignalSpy read(&s, &Search::filesChanged);
        s.show();
        QVERIFY(s.isOpen() && s.loading() && shell.shellTakesKeyboard());
        QTRY_VERIFY(!s.loading());
        QVERIFY(s.find(u"  "_s).isEmpty());
        // Apps, settings, files; the near ones and those that start with it first.
        QCOMPARE(namesOf(s.find(u" CAL"_s)), (QStringList{u"Calendar"_s, u"Local Notes"_s, u"Dark Mode"_s, u"calls.pdf"_s, u"caloop"_s, u"calm.txt"_s, u"my cal.png"_s, u"vocal.mp3"_s}));
        QCOMPARE(s.find(u"calm.txt"_s).first().toMap()[u"where"_s].toString(), u"~/Work/deep"_s);

        QStringList opened;
        s.onFile = [&](const QString &p, bool reveal) { opened << QFileInfo(p).fileName() + (reveal ? u"!"_s : QString()); };
        s.onSetting = [&](const QString &id) { opened << id; };
        s.choose(s.find(u"calls"_s).first().toMap(), true);
        QVERIFY(!s.isOpen() && !shell.shellTakesKeyboard());
        s.choose(s.find(u"dark"_s).first().toMap());
        QCOMPARE(opened, (QStringList{u"calls.pdf!"_s, u"dark"_s}));
        s.choose(s.find(u"calendar"_s).first().toMap());
        QTRY_COMPARE(shell.focusedAppId(), u"cal"_s);
    }

    void stopsAtTheLimit() { QCOMPARE(FileIndex::read(m_dir.filePath(u"home"_s), 3).size(), std::size_t(3)); }

    void remembersCopies()
    {
        SimulatedShell shell(apps(), {}, 1ms);
        const QString config = m_dir.filePath(u"clipboard.json"_s);
        {
            ClipboardHistory h(&shell, config);
            auto *clipboard = QGuiApplication::clipboard();
            clipboard->setText(u"one"_s);
            clipboard->setText(u"two\n  lines"_s);
            clipboard->setText(u" \n"_s);
            clipboard->setText(u"one"_s);
            QCOMPARE(h.count(), 2);
            QCOMPARE(h.find({}).first().toMap()[u"text"_s].toString(), u"one"_s);
            QCOMPARE(h.find(u"LINES"_s).first().toMap()[u"text"_s].toString(), u"two lines"_s);

            auto *secret = new QMimeData;
            secret->setText(u"password"_s);
            secret->setData(u"x-kde-passwordManagerHint"_s, "secret");
            clipboard->setMimeData(secret);
            QCOMPARE(h.count(), 2);

            QImage picture(40, 20, QImage::Format_RGB32);
            picture.fill(Qt::red);
            clipboard->setImage(picture);
            QCOMPARE(h.count(), 3);
            const auto shown = h.find({}).first().toMap();
            CopiedPictures pictures(&h);
            QCOMPARE(pictures.requestImage(shown[u"number"_s].toString(), nullptr, QSize(0, 10)).size(), QSize(20, 10));

            // Chosen again, it is the last one copied.
            h.show();
            QVERIFY(shell.shellTakesKeyboard());
            h.choose(h.find(u"two"_s).first().toMap()[u"number"_s].toInt());
            QVERIFY(!h.isOpen());
            QCOMPARE(clipboard->text(), u"two\n  lines"_s);
            QCOMPARE(h.count(), 3);
            QCOMPARE(h.find({}).first().toMap()[u"text"_s].toString(), u"two lines"_s);

            for (int i = 0; i < 60; ++i) h.addText(QString::number(i));
            QCOMPARE(h.count(), ClipboardHistory::kMost);
            h.setRemember(false);
            clipboard->setText(u"three"_s);
            QCOMPARE(h.count(), 0);
        }
        QVERIFY(!ClipboardHistory(&shell, config).remember());
    }
};

QTEST_MAIN(SearchTest)
#include "search_test.moc"
