#pragma once

#include <QByteArray>
#include <QByteArrayView>
#include <QString>

#include <algorithm>
#include <array>
#include <deque>
#include <functional>
#include <optional>
#include <span>
#include <vector>

namespace nexit {

/// A colour as programs name it: the one of the profile, one of 256, or RGB.
struct CellColor {
    enum Kind : quint8 { Normal, Palette, Rgb };
    Kind kind = Normal;
    quint8 r = 0, g = 0, b = 0; ///< `r` is the number in the palette.

    static constexpr CellColor palette(int n) { return {Palette, quint8(n)}; }
    static constexpr CellColor rgb(int r, int g, int b) { return {Rgb, quint8(r), quint8(g), quint8(b)}; }
    bool operator==(const CellColor &) const = default;
};

struct CellStyle {
    enum Flag : quint16 { Bold = 1, Faint = 2, Italic = 4, Underline = 8, Blink = 16, Inverse = 32, Invisible = 64, Strikethrough = 128 };
    CellColor fg, bg;
    quint16 flags = 0;
    bool operator==(const CellStyle &) const = default;
};

struct Cell {
    char32_t code = 0;  ///< 0: nothing was written here, or the second half of a wide character.
    char32_t mark = 0;  ///< An accent on it.
    CellStyle style;
    quint8 width = 1;   ///< 2: it goes on in the next cell; 0: that is this one.
};

struct ScreenLine {
    std::vector<Cell> cells;
    bool wrapped = false; ///< Goes on from the line above.

    /// Without what is empty at the end.
    [[nodiscard]] int length() const;
};

/// A place in the text. Rows count from the first line there ever was, so that
/// a place stays the same when old lines are thrown away.
struct CellPos {
    qint64 row = 0;
    int x = 0;
    auto operator<=>(const CellPos &) const = default;
};

/// What a terminal knows: the text with its colours, the cursor and the modes.
/// It understands what programs write for xterm.
class Screen {
public:
    enum class Mouse { None, Click, Buttons, Drag, Move };
    enum class MouseFormat { Normal, Utf8, Sgr, Urxvt };
    enum class CursorShape { Default, Block, Underline, Bar };
    enum Button { Left = 0, Middle = 1, Right = 2, WheelUp = 64, WheelDown = 65, WheelLeft = 66, WheelRight = 67 };
    enum class Act { Press, Release, Motion };

    explicit Screen(int scrollback = 10000, int columns = 80, int rows = 24);

    // What happens
    std::function<void(const QByteArray &)> onAnswer; ///< For the program.
    std::function<void(const QString &)> onTitle;
    std::function<void()> onBell;

    /// What the program printed; sequences may be split anywhere.
    void write(QByteArrayView bytes);
    /// The text flows into the new width. `follow` are places that move with
    /// their text.
    void resize(int columns, int rows, std::span<CellPos *const> follow = {});

    // Text
    [[nodiscard]] int columns() const { return m_columns; }
    [[nodiscard]] int rows() const { return m_rows; }
    /// The first and the one after the last line that is kept.
    [[nodiscard]] qint64 firstRow() const { return m_page->dropped; }
    [[nodiscard]] qint64 endRow() const { return m_page->dropped + qint64(m_page->lines.size()); }
    /// Where the screen begins, without what was scrolled out of it.
    [[nodiscard]] qint64 topRow() const { return endRow() - m_rows; }
    [[nodiscard]] const ScreenLine &line(qint64 row) const { return m_page->lines[std::size_t(row - m_page->dropped)]; }
    /// From `a` to before `b`; lines that were only wrapped are joined.
    [[nodiscard]] QString text(CellPos a, CellPos b) const;
    /// All of the line on the screen, for tests.
    [[nodiscard]] QString rowText(int y) const;
    /// The word at this place; nothing between words.
    [[nodiscard]] std::optional<std::pair<CellPos, CellPos>> wordAt(CellPos at) const;

    // State
    [[nodiscard]] CellPos cursor() const { return {topRow() + m_page->y, std::min(m_page->x, m_columns - 1)}; }
    [[nodiscard]] bool cursorVisible() const { return m_cursorVisible; }
    [[nodiscard]] CursorShape cursorShape() const { return m_cursorShape; }
    [[nodiscard]] bool reversed() const { return m_reversed; }
    [[nodiscard]] bool otherScreen() const { return m_page == &m_other; } ///< As full-screen programs use.
    [[nodiscard]] Mouse mouse() const { return m_mouse; }
    [[nodiscard]] bool pastesMarked() const { return m_pastesMarked; }
    [[nodiscard]] bool reportsFocus() const { return m_reportsFocus; }
    [[nodiscard]] bool wheelIsArrows() const { return m_wheelIsArrows; }
    [[nodiscard]] bool cursorKeysApp() const { return m_cursorKeysApp; }

    /// What the program gets to hear about the mouse; empty: it does not care.
    /// No button: the pointer only moves.
    [[nodiscard]] QByteArray mouseReport(std::optional<Button> button, Act act, int x, int y, Qt::KeyboardModifiers mods = {}) const;

private:
    struct Charset {
        std::array<bool, 2> drawing{};
        int current = 0;
    };
    struct Page {
        std::deque<ScreenLine> lines;
        qint64 dropped = 0;
        int x = 0, y = 0;     ///< x may be one past the end: the next character wraps.
        int top = 0, bottom = 0; ///< What scrolls.
        Charset charset;
        int savedX = 0, savedY = 0;
        CellStyle savedStyle;
        Charset savedCharset;
    };
    enum class State { Ground, Escape, SkipOne, Charset0, Charset1, Csi, Osc, OscEscape, String, StringEscape };
    struct Param {
        int value = 0;
        bool sub = false; ///< Follows a colon.
    };

    // Parser
    void feed(unsigned char c);
    void control(unsigned char c);
    void escape(unsigned char c);
    void csi(unsigned char c);
    void runCsi(unsigned char c);
    void runOsc();
    void decMode(int mode, bool on);
    void style();
    void answer(const QByteArray &text) const;
    /// A missing parameter, and 0, is 1.
    [[nodiscard]] int count(std::size_t i) const { return i < m_params.size() && m_params[i].value > 0 ? m_params[i].value : 1; }
    [[nodiscard]] int param(std::size_t i) const { return i < m_params.size() ? m_params[i].value : 0; }

    // Text
    void put(char32_t c);
    ScreenLine &at(int y) { return m_page->lines[m_page->lines.size() - std::size_t(m_rows) + std::size_t(y)]; }
    ScreenLine &here() { return at(m_page->y); }
    [[nodiscard]] ScreenLine blank() const;
    [[nodiscard]] Cell empty() const
    {
        Cell c;
        c.style.bg = m_style.bg;
        return c;
    }
    void erase(ScreenLine &line, int from, int to);
    void eraseDisplay(int what);
    void eraseLine(int what);
    void insertCells(int n);
    void deleteCells(int n);
    void insertLines(int n);
    void deleteLines(int n);
    void scrollUp(int from, int n);
    void scrollDown(int from, int n);
    void index();
    void reverseIndex();
    void tab(int n);
    void moveTo(int x, int y);
    void setX(int x) { m_page->x = std::clamp(x, 0, m_columns - 1); }
    void setY(int y) { m_page->y = std::clamp(y, 0, m_rows - 1); }
    void moveX(int by) { setX(std::min(m_page->x, m_columns - 1) + by); }
    void moveY(int by);
    void trim(Page &page) const;
    void saveCursor();
    void restoreCursor();
    void usePage(bool other);
    void softReset();
    void reset();
    void start(Page &page) const;
    void reflow(int columns, std::span<CellPos *const> follow);

    int m_columns, m_rows, m_scrollback;
    Page m_main, m_other;
    Page *m_page = &m_main;
    CellStyle m_style;
    std::vector<bool> m_tabs;
    char32_t m_last = 0;

    State m_state = State::Ground;
    std::vector<Param> m_params;
    int m_value = 0;
    bool m_any = false, m_colon = false;
    char m_prefix = 0, m_intermediate = 0;
    QByteArray m_string;
    char32_t m_utf = 0;
    int m_utfLeft = 0;
    char32_t m_utfLeast = 0;

    bool m_insert = false, m_newLine = false, m_cursorKeysApp = false, m_reversed = false, m_origin = false, m_wrap = true;
    bool m_cursorVisible = true, m_reportsFocus = false, m_wheelIsArrows = true, m_pastesMarked = false;
    CursorShape m_cursorShape = CursorShape::Default;
    Mouse m_mouse = Mouse::None;
    MouseFormat m_mouseFormat = MouseFormat::Normal;
};

} // namespace nexit
