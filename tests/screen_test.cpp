#include "skal/char_width.h"
#include "skal/screen.h"

#include <QTest>

using namespace nexit;
using namespace Qt::StringLiterals;

class ScreenTest : public QObject {
    Q_OBJECT

    std::unique_ptr<Screen> t;
    QByteArray sent;

    QStringList rows() const
    {
        QStringList out;
        for (int y = 0; y < t->rows(); ++y) out << t->rowText(y);
        return out;
    }
    const Cell &cell(int x, int y = 0) const { return t->line(t->topRow() + y).cells[std::size_t(x)]; }

private slots:
    void init()
    {
        sent.clear();
        t = std::make_unique<Screen>(100, 20, 5);
        t->onAnswer = [this](const QByteArray &b) { sent += b; };
    }

    void queriesLeaveTextAndStyleAlone()
    {
        t->write("\x1b[>4;2m\x1b[?u\x1b[>1u\x1b[?2026$p\x1bP+q544e\x1b\\\x1bP$qm\x1b\\\x1b_Gi=1\x1b\\\x1b[2 qok");
        QCOMPARE(t->rowText(0), u"ok"_s);
        QCOMPARE(cell(0).style, CellStyle());
        QCOMPARE(t->cursorShape(), Screen::CursorShape::Block);
    }

    void colours()
    {
        t->write("\x1b[4:3mA\x1b[4:0mB\x1b[38:2::1:2:3mC\x1b[38:2:1:2:3mD\x1b[38;2;1;2;3mE\x1b[38:5:9mF\x1b[0;58;2;9;9;9;1mG\x1b[22mH\x1b[38mI\x1b[38;2;1mJ\x1b[0;97;104mK");
        QCOMPARE(t->rowText(0), u"ABCDEFGHIJK"_s);
        QCOMPARE(cell(0).style.flags, CellStyle::Underline);
        QCOMPARE(cell(1).style.flags, 0);
        for (int x : {2, 3, 4}) QCOMPARE(cell(x).style.fg, CellColor::rgb(1, 2, 3));
        QCOMPARE(cell(5).style.fg, CellColor::palette(9));
        QCOMPARE(cell(6).style.flags, CellStyle::Bold);
        QCOMPARE(cell(7).style.flags, 0);
        QCOMPARE(cell(10).style.fg, CellColor::palette(15));
        QCOMPARE(cell(10).style.bg, CellColor::palette(12));
    }

    void missingParameters()
    {
        t->write("\x1b[;5Hx\x1b[3Hy\x1b[0;0rz");
        QCOMPARE(t->rowText(0), u"z   x"_s);
        QCOMPARE(t->rowText(2), u"y"_s);
    }

    void splitAnywhere()
    {
        QString title;
        t->onTitle = [&](const QString &s) { title = s; };
        for (const char c : QByteArray("a\x1b[1;31mb\x1bP+q\x1b\\c\x1b]0;one;дв\x07й漢")) t->write({&c, 1});
        QCOMPARE(t->rowText(0), u"abcй漢"_s);
        QCOMPARE(title, u"one;дв"_s);
        t->write("\xff\xe2\x82!");
        QCOMPARE(t->rowText(0), u"abcй漢\ufffd\ufffd!"_s);
    }

    void cursorStaysWithItsText()
    {
        t->write("a sentence of 26 letters..\r\n$ cd");
        t->resize(10, 5);
        t->write("X");
        QCOMPARE(rows(), (QStringList{u"a sentence"_s, u" of 26 let"_s, u"ters.."_s, u"$ cdX"_s, u""_s}));
        t->resize(40, 5);
        t->write("Y");
        QCOMPARE(t->rowText(0), u"a sentence of 26 letters.."_s);
        QCOMPARE(t->rowText(1), u"$ cdXY"_s);
        t->resize(30, 3);
        t->write("\x1b[2;5H\x1b[K");
        t->resize(40, 3);
        QCOMPARE(t->rowText(1), u"$ cd"_s);
    }

    void placesFollowTheirText()
    {
        t->write("0123456789abcdefghijKLMNO\r\nend");
        CellPos a{0, 12}, b{1, 3}; // c to N
        QCOMPARE(t->text(a, b), u"cdefghijKLM"_s);
        CellPos *follow[] = {&a, &b};
        t->resize(7, 4, follow);
        QCOMPARE(t->text(a, b), u"cdefghijKLM"_s);
        QCOMPARE(t->text({t->firstRow(), 0}, {t->endRow(), 0}), u"0123456789abcdefghijKLMNO\nend"_s);
        t->resize(50, 4, follow);
        QCOMPARE(t->text(a, b), u"cdefghijKLM"_s);
    }

    void scrollback()
    {
        for (int i = 0; i < 300; ++i) t->write(QByteArray::number(i) + "\r\n");
        QCOMPARE(t->endRow() - t->firstRow(), 105);
        QCOMPARE(t->endRow(), 301);
        QCOMPARE(t->text({200, 0}, {200, 20}), u"200"_s);
        t->resize(20, 10); // comes back into the larger screen
        QCOMPARE(t->rowText(0), u"291"_s);
        t->write("\x1b[3J");
        QCOMPARE(t->firstRow(), t->topRow());
    }

    void regions()
    {
        t->write("1\r\n2\r\n3\r\n4\r\n5\x1b[2;4r\x1b[2H\x1b[L*");
        QCOMPARE(rows(), (QStringList{u"1"_s, u"*"_s, u"2"_s, u"3"_s, u"5"_s}));
        t->write("\x1b[M\x1b[4H\nn");
        QCOMPARE(rows(), (QStringList{u"1"_s, u"3"_s, u""_s, u"n"_s, u"5"_s}));
        t->write("\x1b[2H\x1bM");
        QCOMPARE(rows(), (QStringList{u"1"_s, u""_s, u"3"_s, u""_s, u"5"_s}));
        t->write("\x1b[r\x1b[1;4r\x1b[4H\nlast"); // the first line is kept, the one below stays
        QCOMPARE(rows(), (QStringList{u""_s, u"3"_s, u""_s, u"last"_s, u"5"_s}));
        QCOMPARE(t->firstRow() + 1, t->topRow());
    }

    void otherScreen()
    {
        t->write("shell\x1b[?1049h\x1b[2J\x1b[Hvim\x1b[?1049l!");
        QCOMPARE(t->rowText(0), u"shell!"_s);
        t->write("\x1b[?1049h\x1b[?1000h\x1b[?2004h\x1b[31mabc\x1b" "cx");
        QVERIFY(!t->otherScreen() && t->mouse() == Screen::Mouse::None && !t->pastesMarked());
        QCOMPARE(t->rowText(0), u"x"_s);
        QCOMPARE(cell(0).style, CellStyle());
    }

    void reports()
    {
        t->write("\x1b[2;3H\x1b[6n\x1b[c\x1b[18t");
        QCOMPARE(sent, "\x1b[2;3R\x1b[?1;2c\x1b[8;5;20t");
    }

    void wideAndCombining()
    {
        t->write(QByteArray(19, 'x') + "漢");
        QCOMPARE(t->rowText(0), QString(19, u'x'));
        QCOMPARE(t->rowText(1), u"漢"_s);
        t->write("\r\nи\u0306!"); // as Mac OS X writes file names
        QCOMPARE(t->rowText(2), u"и\u0306!"_s);
        t->write("\r\n漢字\x1b[4;2Hx");
        QCOMPARE(t->rowText(3), u" x字"_s);
        t->resize(3, 20);
        t->resize(20, 5);
        QVERIFY(t->text({t->firstRow(), 0}, {t->endRow(), 0}).startsWith(QString(19, u'x') + u'漢'));
        QCOMPARE(charWidth(U'😀'), 2);
    }

    void wrapping()
    {
        t->write(QByteArray(20, 'a') + "\x1b[K\rb"); // erasing at the edge takes nothing
        QCOMPARE(t->rowText(0), u'b' + QString(19, u'a'));
        t->write("\x1b[2;20Hc\bd"); // back from the edge
        QCOMPARE(t->rowText(1).trimmed(), u"dc"_s);
        t->write("\x1b[?7l\x1b[3H" + QByteArray(25, 'e') + "f\x1b[?7h");
        QCOMPARE(t->rowText(2), QString(19, u'e') + u'f');
        t->write("\x1b[4Ha\tb\tc\x1b[Zd");
        QCOMPARE(t->rowText(3), u"a       b       d"_s);
        t->write("\x1b[4H\x1b[2P\x1b[3@xy");
        QCOMPARE(t->rowText(3), u"xy       b       d"_s);
    }

    void drawing()
    {
        t->write("\x1b(0lqk\x1b(Bq");
        QCOMPARE(t->rowText(0), u"┌─┐q"_s);
    }

    void words()
    {
        t->write("see /usr/share-x и дума" );
        const auto word = [&](int x, int y = 0) {
            const auto w = t->wordAt({y, x});
            return w ? t->text(w->first, w->second) : QString();
        };
        QCOMPARE(word(6), u"usr"_s);
        QCOMPARE(word(3), QString());
        QCOMPARE(word(1, 1), u"дума"_s); // over the edge
    }

    void mouse()
    {
        QVERIFY(t->mouseReport(Screen::Left, Screen::Act::Press, 1, 1).isEmpty());
        t->write("\x1b[?1002h\x1b[?1006h");
        QCOMPARE(t->mouseReport(Screen::Left, Screen::Act::Press, 1, 1), "\x1b[<0;2;2M");
        QCOMPARE(t->mouseReport(Screen::Left, Screen::Act::Motion, 3, 1), "\x1b[<32;4;2M");
        QCOMPARE(t->mouseReport(Screen::Left, Screen::Act::Release, 3, 2), "\x1b[<0;4;3m");
        QVERIFY(t->mouseReport({}, Screen::Act::Motion, 3, 2).isEmpty());
        QCOMPARE(t->mouseReport(Screen::WheelUp, Screen::Act::Press, 0, 0), "\x1b[<64;1;1M");
        t->write("\x1b[?1003h\x1b[?1006l");
        QCOMPARE(t->mouseReport({}, Screen::Act::Motion, 0, 0), QByteArray("\x1b[MC!!"));
        QCOMPARE(t->mouseReport(Screen::Left, Screen::Act::Release, 0, 0), QByteArray("\x1b[M#!!"));
    }

    /// Nothing that a program writes may break it.
    void nonsense()
    {
        std::srand(7);
        const QByteArray alphabet = "\x1b\x1b\x1b[[[;;;0123456789?HJKLMPXSTABCDEFGrhlm@bZIg 7c\n\r\t\bxyz漢\xcc\x86()0]\x07";
        for (int round = 0; round < 300; ++round) {
            QByteArray s;
            for (int i = 0; i < 400; ++i) s += alphabet[std::rand() % alphabet.size()];
            t->write(s);
            CellPos a{t->firstRow() + std::rand() % 5, std::rand() % t->columns()};
            CellPos *follow[] = {&a};
            t->resize(1 + std::rand() % 30, 1 + std::rand() % 12, follow);
            QVERIFY(t->endRow() - t->firstRow() >= t->rows());
            for (qint64 r = t->firstRow(); r < t->endRow(); ++r) QCOMPARE(int(t->line(r).cells.size()), t->columns());
            QVERIFY(t->cursor().row < t->endRow() && t->cursor().row >= t->topRow());
            (void)t->text({t->firstRow(), 0}, {t->endRow(), 0});
            (void)t->wordAt(t->cursor());
        }
    }

    void fast()
    {
        t = std::make_unique<Screen>(10000, 120, 40);
        const QByteArray line = QByteArray(100, 'x') + "\r\n";
        QBENCHMARK_ONCE {
            for (int i = 0; i < 100'000; ++i) t->write(line); // 10 MB
        }
    }
};

QTEST_APPLESS_MAIN(ScreenTest)
#include "screen_test.moc"
