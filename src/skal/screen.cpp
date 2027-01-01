#include "screen.h"

#include "char_width.h"

#include <algorithm>
#include <utility>

namespace nexit {

namespace {
constexpr int kLongest = 1 << 20; ///< Strings that never end are given up.

/// The line drawing characters of the VT100, from '_' on.
constexpr char32_t kDrawing[] = {
    0x00a0, 0x25c6, 0x2592, 0x2409, 0x240c, 0x240d, 0x240a, 0x00b0, 0x00b1, 0x2424, 0x240b, 0x2518, 0x2510, 0x250c, 0x2514, 0x253c,
    0x23ba, 0x23bb, 0x2500, 0x23bc, 0x23bd, 0x251c, 0x2524, 0x2534, 0x252c, 0x2502, 0x2264, 0x2265, 0x03c0, 0x2260, 0x00a3, 0x00b7,
};

/// How much of a line that goes on below is text: its last cell stays empty if
/// a wide character did not fit.
std::size_t filled(const ScreenLine &line, const ScreenLine &next)
{
    const auto &end = line.cells.back();
    return line.cells.size() - (end.code == 0 && end.width == 1 && next.cells.front().width == 2 ? 1 : 0);
}

void append(QString &to, const Cell &c)
{
    if (c.width == 0) return;
    to += QString::fromUcs4(&c.code, 1);
    if (c.code == 0) to.back() = u' ';
    if (c.mark) to += QString::fromUcs4(&c.mark, 1);
}
} // namespace

int ScreenLine::length() const
{
    auto n = cells.size();
    while (n > 0 && cells[n - 1].code == 0 && cells[n - 1].width != 0) --n;
    return int(n);
}

Screen::Screen(int scrollback, int columns, int rows) : m_columns(std::max(columns, 1)), m_rows(std::max(rows, 1)), m_scrollback(std::max(scrollback, 0))
{
    start(m_main);
    start(m_other);
    for (int i = 0; i < m_columns; ++i) m_tabs.push_back(i % 8 == 0);
}

void Screen::start(Page &page) const
{
    const qint64 dropped = page.dropped + qint64(page.lines.size());
    page = {};
    page.dropped = dropped; // places of before stay places of before
    page.bottom = m_rows - 1;
    page.lines.resize(std::size_t(m_rows));
    for (auto &l : page.lines) l.cells.resize(std::size_t(m_columns));
}

ScreenLine Screen::blank() const
{
    return {std::vector<Cell>(std::size_t(m_columns), empty())};
}

void Screen::trim(Page &page) const
{
    const auto most = std::size_t(m_rows + (&page == &m_other ? 0 : m_scrollback));
    while (page.lines.size() > most) {
        page.lines.pop_front();
        ++page.dropped;
    }
}

// MARK: reading

void Screen::write(QByteArrayView bytes)
{
    for (const char c : bytes) feed(static_cast<unsigned char>(c));
}

void Screen::feed(unsigned char c)
{
    // These end whatever goes on.
    if (c == 0x18 || c == 0x1a) {
        m_state = State::Ground;
        m_utfLeft = 0;
        return;
    }
    switch (m_state) {
    case State::Ground:
        if (m_utfLeft > 0) {
            if ((c & 0xc0) == 0x80) {
                m_utf = m_utf << 6 | (c & 0x3f);
                if (--m_utfLeft == 0) put(m_utf < m_utfLeast || m_utf > 0x10ffff || (m_utf >= 0xd800 && m_utf < 0xe000) ? 0xfffd : m_utf);
                return;
            }
            m_utfLeft = 0;
            put(0xfffd);
        }
        if (c < 0x20) control(c);
        else if (c < 0x7f) put(c);
        else if (c == 0x7f) return;
        else if (c >= 0xc2 && c < 0xe0) { m_utf = c & 0x1f; m_utfLeft = 1; m_utfLeast = 0x80; }
        else if (c >= 0xe0 && c < 0xf0) { m_utf = c & 0x0f; m_utfLeft = 2; m_utfLeast = 0x800; }
        else if (c >= 0xf0 && c < 0xf5) { m_utf = c & 0x07; m_utfLeft = 3; m_utfLeast = 0x10000; }
        else put(0xfffd);
        return;
    case State::Escape:
        if (c < 0x20) control(c);
        else escape(c);
        return;
    case State::SkipOne:
        m_state = State::Ground;
        return;
    case State::Charset0:
    case State::Charset1:
        m_page->charset.drawing[m_state == State::Charset1] = c == '0';
        m_state = State::Ground;
        return;
    case State::Csi:
        if (c < 0x20) control(c);
        else csi(c);
        return;
    case State::Osc:
    case State::String:
        if (c == 0x07) {
            if (m_state == State::Osc) runOsc();
            m_state = State::Ground;
        } else if (c == 0x1b) {
            m_state = m_state == State::Osc ? State::OscEscape : State::StringEscape;
        } else if (m_string.size() >= kLongest) {
            m_state = State::Ground;
        } else {
            m_string += char(c);
        }
        return;
    case State::OscEscape:
    case State::StringEscape: {
        const bool osc = m_state == State::OscEscape;
        if (c == '\\') {
            if (osc) runOsc();
            m_state = State::Ground;
        } else {
            m_state = osc ? State::Osc : State::String;
        }
        return;
    }
    }
}

void Screen::control(unsigned char c)
{
    switch (c) {
    case 0x07:
        if (onBell) onBell();
        return;
    case 0x08: return moveX(-1);
    case 0x09: return tab(1);
    case 0x0a:
    case 0x0b:
    case 0x0c:
        index();
        if (m_newLine) m_page->x = 0;
        return;
    case 0x0d: m_page->x = 0; return;
    case 0x0e: m_page->charset.current = 1; return;
    case 0x0f: m_page->charset.current = 0; return;
    case 0x1b: m_state = State::Escape; return;
    default: return;
    }
}

void Screen::escape(unsigned char c)
{
    m_state = State::Ground;
    switch (c) {
    case '[':
        m_state = State::Csi;
        m_params.clear();
        m_value = 0;
        m_any = m_colon = false;
        m_prefix = m_intermediate = 0;
        return;
    case ']':
    case 'P': // settings and pictures
    case '_':
    case '^':
    case 'X':
        m_state = c == ']' ? State::Osc : State::String;
        m_string.clear();
        return;
    case '#':
    case '%':
    case ' ':
    case '*':
    case '+': m_state = State::SkipOne; return;
    case '(': m_state = State::Charset0; return;
    case ')': m_state = State::Charset1; return;
    case '7': return saveCursor();
    case '8': return restoreCursor();
    case 'D': return index();
    case 'E':
        index();
        m_page->x = 0;
        return;
    case 'H': m_tabs[std::size_t(std::min(m_page->x, m_columns - 1))] = true; return;
    case 'M': return reverseIndex();
    case 'c': return reset();
    default: return; // the keypad is always numbers
    }
}

void Screen::csi(unsigned char c)
{
    if (c >= '<' && c <= '?') {
        m_prefix = char(c);
    } else if (c >= '0' && c <= '9') {
        m_any = true;
        if (m_value < 1 << 24) m_value = m_value * 10 + c - '0';
    } else if (c == ';' || c == ':') {
        if (m_params.size() < 64) m_params.push_back({m_value, m_colon});
        m_any = true;
        m_value = 0;
        m_colon = c == ':';
    } else if (c < '0') {
        m_intermediate = char(c);
    } else if (c < 0x7f) {
        if (m_any && m_params.size() < 64) m_params.push_back({m_value, m_colon});
        m_state = State::Ground;
        runCsi(c);
    }
}

void Screen::runCsi(unsigned char c)
{
    if (m_intermediate) {
        if (m_intermediate == ' ' && c == 'q') {
            const int n = param(0);
            m_cursorShape = n == 0 || n > 6 ? CursorShape::Default : n <= 2 ? CursorShape::Block : n <= 4 ? CursorShape::Underline : CursorShape::Bar;
        } else if (m_intermediate == '!' && c == 'p') {
            softReset();
        }
        return;
    }
    if (m_prefix) { // `CSI ? …` and so on are other commands than `CSI …`
        if (m_prefix == '?' && (c == 'h' || c == 'l'))
            for (const auto &p : m_params) decMode(p.value, c == 'h');
        else if (m_prefix == '>' && c == 'c') answer("\x1b[>0;0;0c");
        else if (m_prefix == '=' && c == 'c') answer("\x1bP!|00000000\x1b\\");
        return;
    }
    switch (c) {
    case '@': return insertCells(count(0));
    case 'A': return moveY(-count(0));
    case 'B':
    case 'e': return moveY(count(0));
    case 'C':
    case 'a': return moveX(count(0));
    case 'D': return moveX(-count(0));
    case 'E':
    case 'F':
        moveY(c == 'E' ? count(0) : -count(0));
        m_page->x = 0;
        return;
    case 'G':
    case '`': return setX(count(0) - 1);
    case 'H':
    case 'f': return moveTo(count(1) - 1, count(0) - 1);
    case 'I': return tab(count(0));
    case 'J': return eraseDisplay(param(0));
    case 'K': return eraseLine(param(0));
    case 'L': return insertLines(count(0));
    case 'M': return deleteLines(count(0));
    case 'P': return deleteCells(count(0));
    case 'S': return scrollUp(m_page->top, count(0));
    case 'T': return scrollDown(m_page->top, count(0));
    case 'X': return erase(here(), std::min(m_page->x, m_columns - 1), std::min(m_page->x + count(0), m_columns));
    case 'Z': return tab(-count(0));
    case 'b':
        if (m_last)
            for (int i = std::min(count(0), m_columns * m_rows); i > 0; --i) put(m_last);
        return;
    case 'c': return answer("\x1b[?1;2c");
    case 'd': return moveTo(std::min(m_page->x, m_columns - 1), count(0) - 1);
    case 'g':
        if (param(0) == 0) m_tabs[std::size_t(std::min(m_page->x, m_columns - 1))] = false;
        else std::ranges::fill(m_tabs, false);
        return;
    case 'h':
    case 'l':
        for (const auto &p : m_params) {
            if (p.value == 4) m_insert = c == 'h';
            if (p.value == 20) m_newLine = c == 'h';
        }
        return;
    case 'm': return style();
    case 'n':
        if (param(0) == 5) answer("\x1b[0n");
        if (param(0) == 6)
            answer("\x1b[" + QByteArray::number(m_page->y + 1 - (m_origin ? m_page->top : 0)) + ';' + QByteArray::number(std::min(m_page->x, m_columns - 1) + 1) + 'R');
        return;
    case 'r': {
        const int top = count(0) - 1, bottom = param(1) == 0 ? m_rows - 1 : std::min(param(1), m_rows) - 1;
        if (top >= bottom) return;
        m_page->top = top;
        m_page->bottom = bottom;
        return moveTo(0, 0);
    }
    case 's': return saveCursor();
    case 'u': return restoreCursor();
    case 't':
        if (param(0) == 18) answer("\x1b[8;" + QByteArray::number(m_rows) + ';' + QByteArray::number(m_columns) + 't');
        return;
    default: return;
    }
}

void Screen::runOsc()
{
    const auto split = m_string.indexOf(';');
    const auto what = split < 0 ? m_string : m_string.first(split);
    if (split >= 0 && (what == "0" || what == "2") && onTitle) onTitle(QString::fromUtf8(QByteArrayView(m_string).sliced(split + 1)));
}

void Screen::answer(const QByteArray &text) const
{
    if (onAnswer) onAnswer(text);
}

void Screen::decMode(int mode, bool on)
{
    const auto mouse = [&](Mouse m) { m_mouse = on ? m : Mouse::None; };
    const auto format = [&](MouseFormat f) { m_mouseFormat = on ? f : MouseFormat::Normal; };
    switch (mode) {
    case 1: m_cursorKeysApp = on; return;
    case 5: m_reversed = on; return;
    case 6:
        m_origin = on;
        return moveTo(0, 0);
    case 7: m_wrap = on; return;
    case 9: return mouse(Mouse::Click);
    case 25: m_cursorVisible = on; return;
    case 47: return usePage(on);
    case 1000:
    case 1001: return mouse(Mouse::Buttons);
    case 1002: return mouse(Mouse::Drag);
    case 1003: return mouse(Mouse::Move);
    case 1004: m_reportsFocus = on; return;
    case 1005: return format(MouseFormat::Utf8);
    case 1006: return format(MouseFormat::Sgr);
    case 1007: m_wheelIsArrows = on; return;
    case 1015: return format(MouseFormat::Urxvt);
    case 1047:
        if (!on) start(m_other);
        return usePage(on);
    case 1048: return on ? saveCursor() : restoreCursor();
    case 1049:
        if (on == otherScreen()) return;
        if (on) {
            saveCursor();
            start(m_other);
            m_other.x = std::min(m_main.x, m_columns - 1);
            m_other.y = m_main.y;
            usePage(true);
        } else {
            usePage(false);
            restoreCursor();
        }
        return;
    case 2004: m_pastesMarked = on; return;
    default: return;
    }
}

void Screen::style()
{
    if (m_params.empty()) m_params.push_back({});
    const auto set = [this](int flag) { m_style.flags |= quint16(flag); };
    const auto unset = [this](int flag) { m_style.flags &= quint16(~flag); };
    for (std::size_t i = 0; i < m_params.size(); ++i) {
        const int p = m_params[i].value;
        // `4:3`, `38:2::r:g:b`: the parts after colons belong to this one.
        std::vector<int> subs;
        while (i + 1 < m_params.size() && m_params[i + 1].sub) subs.push_back(m_params[++i].value);

        // 38;5;n  38;2;r;g;b  38:2:space:r:g:b
        const auto extended = [&]() -> std::optional<CellColor> {
            std::vector<int> v = subs;
            if (subs.empty())
                for (auto k = i + 1; k < m_params.size() && v.size() < 4; ++k) v.push_back(m_params[k].value);
            if (v.empty()) return {};
            std::optional<CellColor> out;
            std::size_t used = 1;
            if (v[0] == 5) {
                if (v.size() >= 2) out = CellColor::palette(v[1] & 0xff);
                used = 2;
            } else if (v[0] == 2) {
                const std::size_t at = !subs.empty() && v.size() >= 5 ? 2 : 1;
                if (v.size() >= at + 3) out = CellColor::rgb(v[at] & 0xff, v[at + 1] & 0xff, v[at + 2] & 0xff);
                used = 4;
            }
            if (subs.empty()) i += std::min(used, v.size());
            return out;
        };

        switch (p) {
        case 0: m_style = {}; break;
        case 1: set(CellStyle::Bold); break;
        case 2: set(CellStyle::Faint); break;
        case 3: set(CellStyle::Italic); break;
        case 4: !subs.empty() && subs[0] == 0 ? unset(CellStyle::Underline) : set(CellStyle::Underline); break;
        case 5: set(CellStyle::Blink); break;
        case 7: set(CellStyle::Inverse); break;
        case 8: set(CellStyle::Invisible); break;
        case 9: set(CellStyle::Strikethrough); break;
        case 21: set(CellStyle::Underline); break;
        case 22: unset(CellStyle::Bold | CellStyle::Faint); break;
        case 23: unset(CellStyle::Italic); break;
        case 24: unset(CellStyle::Underline); break;
        case 25: unset(CellStyle::Blink); break;
        case 27: unset(CellStyle::Inverse); break;
        case 28: unset(CellStyle::Invisible); break;
        case 29: unset(CellStyle::Strikethrough); break;
        case 38:
            if (const auto c = extended()) m_style.fg = *c;
            break;
        case 39: m_style.fg = {}; break;
        case 48:
            if (const auto c = extended()) m_style.bg = *c;
            break;
        case 49: m_style.bg = {}; break;
        case 58: extended(); break; // the colour of the underline is not shown
        default:
            if (p >= 30 && p < 38) m_style.fg = CellColor::palette(p - 30);
            else if (p >= 40 && p < 48) m_style.bg = CellColor::palette(p - 40);
            else if (p >= 90 && p < 98) m_style.fg = CellColor::palette(p - 90 + 8);
            else if (p >= 100 && p < 108) m_style.bg = CellColor::palette(p - 100 + 8);
        }
    }
}

// MARK: writing

void Screen::put(char32_t c)
{
    auto &p = *m_page;
    if (p.charset.drawing[std::size_t(p.charset.current)] && c >= 0x5f && c < 0x7f) c = kDrawing[c - 0x5f];
    const int width = charWidth(c);
    if (width == 0) {
        // An accent belongs to the character before it.
        int x = p.x - 1;
        auto &cells = here().cells;
        if (x >= 0 && cells[std::size_t(x)].width == 0) --x;
        if (c >= 0xa0 && x >= 0 && cells[std::size_t(x)].code && !cells[std::size_t(x)].mark) cells[std::size_t(x)].mark = c;
        return;
    }
    m_last = c;
    if (width > m_columns) return;
    if (p.x + width > m_columns) {
        if (m_wrap) {
            index();
            p.x = 0;
            here().wrapped = true;
        } else {
            p.x = m_columns - width;
        }
    }
    if (m_insert) insertCells(width);
    auto &cells = here().cells;
    const auto x = std::size_t(p.x);
    // Half of a wide character cannot stay.
    if (cells[x].width == 0 && x > 0) cells[x - 1] = empty();
    if (const auto after = x + std::size_t(width); after < cells.size() && cells[after].width == 0) cells[after] = empty();
    cells[x] = {c, 0, m_style, quint8(width)};
    if (width == 2) cells[x + 1] = {0, 0, m_style, 0};
    p.x += width;
}

void Screen::erase(ScreenLine &line, int from, int to)
{
    if (from >= to) return;
    auto &c = line.cells;
    if (from > 0 && c[std::size_t(from)].width == 0) c[std::size_t(from) - 1] = empty();
    if (to < m_columns && c[std::size_t(to)].width == 0) c[std::size_t(to)] = empty();
    std::fill(c.begin() + from, c.begin() + to, empty());
}

void Screen::eraseLine(int what)
{
    const int x = m_page->x;
    if (what != 1 && x == 0) here().wrapped = false;
    if (what == 0) erase(here(), x, m_columns); // nothing if a full line waits to wrap
    else if (what == 1) erase(here(), 0, std::min(x + 1, m_columns));
    else if (what == 2) erase(here(), 0, m_columns);
}

void Screen::eraseDisplay(int what)
{
    auto &p = *m_page;
    const auto lines = [&](int from, int to) {
        for (int y = from; y < to; ++y) at(y) = blank();
    };
    switch (what) {
    case 0:
        eraseLine(0);
        return lines(p.y + 1, m_rows);
    case 1:
        eraseLine(1);
        return lines(0, p.y);
    case 2: return lines(0, m_rows);
    case 3:
        while (p.lines.size() > std::size_t(m_rows)) {
            p.lines.pop_front();
            ++p.dropped;
        }
        return;
    default: return;
    }
}

void Screen::insertCells(int n)
{
    auto &c = here().cells;
    const int x = std::min(m_page->x, m_columns - 1);
    n = std::min(n, m_columns - x);
    if (x > 0 && c[std::size_t(x)].width == 0) c[std::size_t(x)] = c[std::size_t(x) - 1] = empty();
    std::move_backward(c.begin() + x, c.end() - n, c.end());
    std::fill_n(c.begin() + x, n, empty());
    if (c.back().width == 2) c.back() = empty();
}

void Screen::deleteCells(int n)
{
    auto &c = here().cells;
    const int x = std::min(m_page->x, m_columns - 1);
    n = std::min(n, m_columns - x);
    if (x > 0 && c[std::size_t(x)].width == 0) c[std::size_t(x) - 1] = empty();
    std::move(c.begin() + x + n, c.end(), c.begin() + x);
    std::fill_n(c.end() - n, n, empty());
    if (c[std::size_t(x)].width == 0) c[std::size_t(x)] = empty();
}

/// Lines from `from` to the end of what scrolls go up.
void Screen::scrollUp(int from, int n)
{
    auto &p = *m_page;
    n = std::min(n, p.bottom - from + 1);
    for (int y = from; y <= p.bottom; ++y) at(y) = y + n <= p.bottom ? std::move(at(y + n)) : blank();
}

void Screen::scrollDown(int from, int n)
{
    auto &p = *m_page;
    n = std::min(n, p.bottom - from + 1);
    for (int y = p.bottom; y >= from; --y) at(y) = y - n >= from ? std::move(at(y - n)) : blank();
}

void Screen::insertLines(int n)
{
    if (m_page->y < m_page->top || m_page->y > m_page->bottom) return;
    m_page->x = 0;
    scrollDown(m_page->y, n);
}

void Screen::deleteLines(int n)
{
    if (m_page->y < m_page->top || m_page->y > m_page->bottom) return;
    m_page->x = 0;
    scrollUp(m_page->y, n);
}

void Screen::index()
{
    auto &p = *m_page;
    if (p.y != p.bottom) {
        if (p.y < m_rows - 1) ++p.y;
        return;
    }
    if (p.top > 0 || &p == &m_other) return scrollUp(p.top, 1);
    // The line at the top goes to those that are kept.
    if (p.bottom == m_rows - 1) p.lines.push_back(blank());
    else p.lines.insert(p.lines.end() - (m_rows - 1 - p.bottom), blank());
    trim(p);
}

void Screen::reverseIndex()
{
    if (m_page->y == m_page->top) scrollDown(m_page->top, 1);
    else if (m_page->y > 0) --m_page->y;
}

void Screen::tab(int n)
{
    int x = std::min(m_page->x, m_columns - 1);
    const int by = n < 0 ? -1 : 1;
    for (int left = std::min(std::abs(n), m_columns); left > 0; --left)
        do x += by;
        while (x > 0 && x < m_columns - 1 && !m_tabs[std::size_t(x)]);
    setX(x);
}

void Screen::moveTo(int x, int y)
{
    setX(x);
    m_page->y = m_origin ? std::clamp(y + m_page->top, m_page->top, m_page->bottom) : std::clamp(y, 0, m_rows - 1);
}

void Screen::moveY(int by)
{
    // What scrolls is not left this way.
    auto &p = *m_page;
    const int least = p.y >= p.top ? p.top : 0, most = p.y <= p.bottom ? p.bottom : m_rows - 1;
    p.y = std::clamp(p.y + by, least, most);
    p.x = std::min(p.x, m_columns - 1);
}

// MARK: states

void Screen::saveCursor()
{
    auto &p = *m_page;
    p.savedX = p.x;
    p.savedY = p.y;
    p.savedStyle = m_style;
    p.savedCharset = p.charset;
}

void Screen::restoreCursor()
{
    auto &p = *m_page;
    p.x = std::min(p.savedX, m_columns);
    p.y = std::min(p.savedY, m_rows - 1);
    m_style = p.savedStyle;
    p.charset = p.savedCharset;
}

void Screen::usePage(bool other)
{
    m_page = other ? &m_other : &m_main;
}

void Screen::softReset()
{
    m_style = {};
    m_insert = m_origin = m_cursorKeysApp = false;
    m_wrap = m_cursorVisible = true;
    m_cursorShape = CursorShape::Default;
    m_page->top = 0;
    m_page->bottom = m_rows - 1;
}

void Screen::reset()
{
    usePage(false);
    softReset();
    m_newLine = m_reversed = m_pastesMarked = m_reportsFocus = false;
    m_wheelIsArrows = true;
    m_mouse = Mouse::None;
    m_mouseFormat = MouseFormat::Normal;
    m_last = 0;
    for (std::size_t i = 0; i < m_tabs.size(); ++i) m_tabs[i] = i % 8 == 0;
    start(m_main);
    start(m_other);
}

// MARK: size

void Screen::resize(int columns, int rows, std::span<CellPos *const> follow)
{
    columns = std::max(columns, 1);
    rows = std::max(rows, 1);
    if (columns == m_columns && rows == m_rows) return;

    // The cursor stays with its text.
    auto &p = m_main;
    CellPos cursor{p.dropped + qint64(p.lines.size()) - m_rows + p.y, p.x};
    std::vector<CellPos *> all{&cursor};
    if (!otherScreen()) all.insert(all.end(), follow.begin(), follow.end());
    if (columns != m_columns) reflow(columns, all);

    const auto last = [&] { return p.dropped + qint64(p.lines.size()) - 1; };
    // Empty rows below the text must not push it out of the screen.
    while (p.lines.size() > std::size_t(rows) && last() > cursor.row && p.lines.back().length() == 0) p.lines.pop_back();
    while (last() - cursor.row >= rows) p.lines.pop_back();
    while (p.lines.size() < std::size_t(rows)) p.lines.push_back({std::vector<Cell>(std::size_t(columns))});

    // Full-screen programs draw again by themselves.
    auto &o = m_other;
    for (auto &l : o.lines) {
        l.cells.resize(std::size_t(columns));
        if (l.cells.back().width == 2) l.cells.back() = {};
    }
    while (o.lines.size() > std::size_t(rows)) {
        if (o.y < rows) {
            o.lines.pop_back();
        } else {
            o.lines.pop_front();
            ++o.dropped;
            --o.y;
        }
    }
    while (o.lines.size() < std::size_t(rows)) o.lines.push_back({std::vector<Cell>(std::size_t(columns))});
    o.x = std::min(o.x, columns - 1);

    for (int i = int(m_tabs.size()); i < columns; ++i) m_tabs.push_back(i % 8 == 0);
    m_columns = columns;
    m_rows = rows;
    trim(p);
    p.x = std::clamp(cursor.x, 0, columns);
    p.y = int(std::clamp<qint64>(cursor.row - (p.dropped + qint64(p.lines.size()) - rows), 0, rows - 1));
    for (auto *page : {&p, &o}) {
        page->top = 0;
        page->bottom = rows - 1;
        page->savedX = std::min(page->savedX, columns - 1);
        page->savedY = std::min(page->savedY, rows - 1);
    }
}

void Screen::reflow(int columns, std::span<CellPos *const> follow)
{
    auto &p = m_main;
    std::deque<ScreenLine> out;
    std::vector<bool> moved(follow.size());
    std::vector<Cell> text;
    std::vector<std::pair<std::size_t, std::size_t>> marks; ///< Which of `follow`, and where in `text`.

    for (std::size_t i = 0; i < p.lines.size();) {
        text.clear();
        marks.clear();
        // All of a line that was wrapped.
        for (bool first = true; i < p.lines.size() && (first || p.lines[i].wrapped); first = false, ++i) {
            const auto &l = p.lines[i];
            const bool goesOn = i + 1 < p.lines.size() && p.lines[i + 1].wrapped;
            const auto n = goesOn ? filled(l, p.lines[i + 1]) : std::size_t(l.length());
            for (std::size_t k = 0; k < follow.size(); ++k)
                if (!moved[k] && follow[k]->row == p.dropped + qint64(i)) {
                    moved[k] = true;
                    marks.emplace_back(k, text.size() + std::size_t(follow[k]->x));
                }
            text.insert(text.end(), l.cells.begin(), l.cells.begin() + std::ptrdiff_t(n));
        }
        // Split again.
        std::size_t from = 0;
        bool first = true;
        do {
            auto n = std::min(text.size() - from, std::size_t(columns));
            if (n > 1 && from + n < text.size() && text[from + n - 1].width == 2) --n;
            const bool end = from + n >= text.size();
            ScreenLine l{.cells = {text.begin() + std::ptrdiff_t(from), text.begin() + std::ptrdiff_t(from + n)}, .wrapped = !first};
            l.cells.resize(std::size_t(columns));
            if (l.cells.back().width == 2) l.cells.back() = {};
            out.push_back(std::move(l));
            for (const auto &[k, at] : marks)
                if (at >= from && (end || at < from + n))
                    *follow[k] = {p.dropped + qint64(out.size()) - 1, int(std::min(at - from, std::size_t(columns)))};
            from += n;
            first = false;
        } while (from < text.size());
    }
    p.lines = std::move(out);
}

// MARK: text

QString Screen::text(CellPos a, CellPos b) const
{
    if (b < a) std::swap(a, b);
    if (a.row < firstRow()) a = {firstRow(), 0};
    QString out;
    for (qint64 row = a.row; row <= b.row && row < endRow(); ++row) {
        const auto &l = line(row);
        if (row > a.row && !l.wrapped) out += u'\n';
        const bool goesOn = row + 1 < endRow() && line(row + 1).wrapped;
        const int end = std::min(row == b.row ? b.x : m_columns, goesOn ? int(filled(l, line(row + 1))) : l.length());
        for (int x = row == a.row ? a.x : 0; x < end; ++x) append(out, l.cells[std::size_t(x)]);
    }
    return out;
}

QString Screen::rowText(int y) const
{
    const qint64 row = topRow() + y;
    return text({row, 0}, {row, m_columns});
}

std::optional<std::pair<CellPos, CellPos>> Screen::wordAt(CellPos at) const
{
    const auto separates = [this](CellPos p) {
        const auto &cells = line(p.row).cells;
        const auto &c = cells[std::size_t(p.x)];
        if (c.width == 0) return false;
        return c.code == 0 || c.code == ' ' || (c.code < 0x80 && QByteArrayView(".:-\\\"*+/'`()[]{}<>|&;,=!?").contains(char(c.code)));
    };
    if (at.row < firstRow() || at.row >= endRow() || at.x >= m_columns || separates(at)) return {};
    CellPos a = at, b = at;
    // A word may go over the edge of the screen.
    for (;;) {
        CellPos before{a.row, a.x - 1};
        if (before.x < 0) {
            if (!line(a.row).wrapped || a.row == firstRow()) break;
            before = {a.row - 1, m_columns - 1};
        }
        if (separates(before)) break;
        a = before;
    }
    for (;;) {
        CellPos after{b.row, b.x + 1};
        if (after.x >= m_columns) {
            if (b.row + 1 >= endRow() || !line(b.row + 1).wrapped) break;
            after = {b.row + 1, 0};
        }
        if (separates(after)) break;
        b = after;
    }
    return std::pair{a, CellPos{b.row, b.x + 1}};
}

// MARK: mouse

QByteArray Screen::mouseReport(std::optional<Button> button, Act act, int x, int y, Qt::KeyboardModifiers mods) const
{
    const bool wheel = button && *button >= WheelUp;
    switch (m_mouse) {
    case Mouse::None: return {};
    case Mouse::Click:
        if (act != Act::Press || !button || wheel) return {};
        break;
    case Mouse::Buttons:
        if (act == Act::Motion) return {};
        break;
    case Mouse::Drag:
        if (act == Act::Motion && !button) return {};
        break;
    case Mouse::Move: break;
    }
    if (wheel && act != Act::Press) return {};
    int code = button ? int(*button) : 3;
    if (act == Act::Motion) code += 32;
    if (act == Act::Release && m_mouseFormat != MouseFormat::Sgr) code = 3;
    if (m_mouse != Mouse::Click) code += (mods & Qt::ShiftModifier ? 4 : 0) + (mods & Qt::AltModifier ? 8 : 0) + (mods & Qt::ControlModifier ? 16 : 0);
    ++x;
    ++y;
    const auto at = QByteArray::number(x) + ';' + QByteArray::number(y);
    switch (m_mouseFormat) {
    case MouseFormat::Sgr: return "\x1b[<" + QByteArray::number(code) + ';' + at + (act == Act::Release ? 'm' : 'M');
    case MouseFormat::Urxvt: return "\x1b[" + QByteArray::number(32 + code) + ';' + at + 'M';
    case MouseFormat::Utf8: {
        const auto one = [](int v) { return v > 2015 ? QByteArray(1, '\0') : QString(QChar(32 + v)).toUtf8(); };
        return "\x1b[M" + QByteArray(1, char(32 + code)) + one(x) + one(y);
    }
    case MouseFormat::Normal: {
        const auto one = [](int v) { return v > 223 ? '\0' : char(32 + v); };
        return "\x1b[M" + QByteArray{}.append(char(32 + code)).append(one(x)).append(one(y));
    }
    }
    return {};
}

} // namespace nexit
