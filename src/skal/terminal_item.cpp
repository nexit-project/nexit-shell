#include "terminal_item.h"

#include <QCursor>
#include <QFontDatabase>
#include <QFontMetricsF>
#include <QGlyphRun>
#include <QGuiApplication>
#include <QInputMethodEvent>
#include <QPainter>
#include <QStyleHints>

#include <algorithm>
#include <cmath>
#include <utility>

namespace nexit {

using namespace Qt::StringLiterals;

namespace {
constexpr QMarginsF kPadding(10, 6, 10, 8);

/// Skal brings its font along, so there is one on every computer.
QString fontFamily()
{
    static const QString family = [] {
        QString name;
        for (const auto &file : {u":/fonts/DejaVuSansMono-Bold.ttf"_s, u":/fonts/DejaVuSansMono.ttf"_s})
            if (const int id = QFontDatabase::addApplicationFont(file); id >= 0) name = QFontDatabase::applicationFontFamilies(id).value(0, name);
        return name.isEmpty() ? QFontDatabase::systemFont(QFontDatabase::FixedFont).family() : name;
    }();
    return family;
}
} // namespace

TerminalItem::TerminalItem(QQuickItem *parent) : QQuickPaintedItem(parent)
{
    setAcceptedMouseButtons(Qt::AllButtons);
    setAcceptHoverEvents(true);
    setFlag(ItemAcceptsInputMethod);
    setCursor(Qt::IBeamCursor);
    m_scroll.setInterval(40);
    connect(&m_scroll, &QTimer::timeout, this, [this] { extend(m_dragAt); });
    setFonts();
}

TerminalItem::~TerminalItem() = default;

void TerminalItem::setSession(SkalSession *s)
{
    if (s == m_session) return;
    if (m_session) m_session->disconnect(this);
    m_session = s;
    m_selecting = Selecting::No;
    if (s) {
        connect(s, &SkalSession::viewChanged, this, [this] {
            update();
            if (m_active) updateInputMethod(Qt::ImCursorRectangle);
        });
        s->setFocused(m_active);
    }
    fit();
    update();
    emit sessionChanged();
}

void TerminalItem::setSettings(SkalSettings *s)
{
    if (s == m_settings) return;
    if (m_settings) m_settings->disconnect(this);
    m_settings = s;
    if (s) connect(s, &SkalSettings::changed, this, [this] { update(); });
    update();
    emit sessionChanged();
}

void TerminalItem::setFontSize(double v)
{
    if (std::exchange(m_fontSize, v) == v) return;
    setFonts();
    fit();
    update();
    emit fontSizeChanged();
}

void TerminalItem::setActive(bool v)
{
    if (std::exchange(m_active, v) == v) return;
    if (v) forceActiveFocus();
    else setFocus(false);
    if (m_session) m_session->setFocused(v);
    m_composing.clear();
    update();
    emit activeChanged();
}

void TerminalItem::setFonts()
{
    QFont font;
    font.setFamilies({fontFamily(), u"Noto Sans Mono CJK SC"_s, u"Noto Color Emoji"_s, u"Noto Sans Symbols2"_s, u"monospace"_s, u"sans-serif"_s});
    font.setPixelSize(int(std::lround(m_fontSize)));
    font.setKerning(false);
    font.setHintingPreference(QFont::PreferVerticalHinting);
    for (int i = 0; i < 4; ++i) {
        font.setBold(i & 1);
        font.setItalic(i & 2);
        QFont own = font;
        own.setFamilies({fontFamily()});
        m_faces[i] = {font, QRawFont::fromFont(own), {}};
    }
    const QFontMetricsF metrics(m_faces[0].font);
    // Whole pixels: backgrounds and frames of neighbours meet exactly.
    m_cell = {std::max(1.0, std::round(metrics.horizontalAdvance(u'm'))), std::ceil(m_fontSize * 1.2)};
    m_baseline = std::round((m_cell.height() - metrics.ascent() - metrics.descent()) / 2 + metrics.ascent());
}

void TerminalItem::componentComplete()
{
    QQuickPaintedItem::componentComplete();
    // Later: now it is not in a window, which the keyboard needs, and the new
    // size would change what this is being made for.
    QMetaObject::invokeMethod(this, [this] {
        m_ready = true;
        fit();
        if (m_active) forceActiveFocus();
    }, Qt::QueuedConnection);
}

void TerminalItem::geometryChange(const QRectF &now, const QRectF &before)
{
    QQuickPaintedItem::geometryChange(now, before);
    if (now.size() != before.size()) fit();
}

void TerminalItem::fit()
{
    // Later, and once: on the way to a new layout a pane may be narrow for a
    // moment, and programs would draw themselves for that.
    if (!m_ready || std::exchange(m_fitting, true)) return;
    QMetaObject::invokeMethod(this, [this] {
        m_fitting = false;
        const QRectF room = QRectF({}, size()).marginsRemoved(kPadding);
        if (!m_session || room.width() < m_cell.width() || room.height() < m_cell.height()) return;
        m_session->resize(int(room.width() / m_cell.width()), int(room.height() / m_cell.height()));
    }, Qt::QueuedConnection);
}

// MARK: painting

double TerminalItem::yOf(qint64 row) const
{
    return kPadding.top() + double(row - m_session->top()) * m_cell.height();
}

TerminalItem::Face &TerminalItem::face(quint16 flags)
{
    return m_faces[(flags & CellStyle::Bold ? 1 : 0) | (flags & CellStyle::Italic ? 2 : 0)];
}

void TerminalItem::paint(QPainter *painter)
{
    if (!m_session || !m_settings) return;
    auto &p = *painter;
    const auto &screen = m_session->screen();
    const auto &look = m_settings->profile();
    const qint64 top = m_session->top(), end = std::min(top + screen.rows(), screen.endRow());
    if (screen.reversed()) p.fillRect(boundingRect(), QColor::fromRgb(look.foreground));
    for (qint64 row = top; row < end; ++row) paintRow(p, row, yOf(row));
    if (const auto at = screen.cursor(); at.row >= top && at.row < end) paintCursor(p);
    for (const auto &m : m_session->marks()) paintRange(p, m.range, m.current ? QColor(0xff, 0x9f, 0x0a, 0xa6) : QColor(0xff, 0xd6, 0x0a, 0x66));
    if (const auto &s = m_session->selection()) paintRange(p, *s, QColor::fromRgba(look.selection));
}

void TerminalItem::paintRow(QPainter &p, qint64 row, double y)
{
    const auto &line = m_session->screen().line(row);
    const auto &look = m_settings->profile();
    const bool reversed = m_session->screen().reversed();
    const double w = m_cell.width(), h = m_cell.height();
    const auto count = int(line.cells.size());

    const auto colours = [&](const CellStyle &s) {
        QRgb fg = look.resolve(s.fg, reversed && s.fg.kind == CellColor::Normal), bg = look.resolve(s.bg, !(reversed && s.bg.kind == CellColor::Normal));
        if (s.flags & CellStyle::Inverse) std::swap(fg, bg);
        return std::pair(fg, bg);
    };
    const auto plain = [&](const CellStyle &s) { return s.bg.kind == CellColor::Normal && !(s.flags & CellStyle::Inverse); };

    // Backgrounds of the same colour in one piece
    for (int x = 0; x < count;) {
        const auto &s = line.cells[std::size_t(x)].style;
        if (plain(s)) {
            ++x;
            continue;
        }
        const QRgb bg = colours(s).second;
        int to = x + 1;
        while (to < count && !plain(line.cells[std::size_t(to)].style) && colours(line.cells[std::size_t(to)].style).second == bg) ++to;
        p.fillRect(QRectF(kPadding.left() + x * w, y, (to - x) * w, h), QColor::fromRgb(bg));
        x = to;
    }

    // Letters of the same look in one run
    QList<quint32> glyphs;
    QList<QPointF> places;
    Face *font = nullptr;
    QColor pen;
    const auto flush = [&] {
        if (glyphs.isEmpty()) return;
        QGlyphRun run;
        run.setRawFont(font->raw);
        run.setGlyphIndexes(glyphs);
        run.setPositions(places);
        p.setPen(pen);
        p.drawGlyphRun({}, run);
        glyphs.clear();
        places.clear();
    };
    for (int x = 0; x < count; ++x) {
        const auto &c = line.cells[std::size_t(x)];
        const auto flags = c.style.flags;
        if (c.width == 0 || flags & CellStyle::Invisible) continue;
        const bool lines = flags & (CellStyle::Underline | CellStyle::Strikethrough);
        if ((c.code == 0 || c.code == ' ') && !lines) continue;
        QColor color = QColor::fromRgb(colours(c.style).first);
        if (flags & CellStyle::Faint) color.setAlphaF(0.5f);
        const QPointF at(kPadding.left() + x * w, y);
        if (lines) {
            const double thick = std::max(1.0, std::round(h / 16));
            if (flags & CellStyle::Underline) p.fillRect(QRectF(at.x(), y + std::min(m_baseline + 2, h - thick), w * c.width, thick), color);
            if (flags & CellStyle::Strikethrough) p.fillRect(QRectF(at.x(), y + std::round(m_baseline * 0.68), w * c.width, thick), color);
            if (c.code == 0 || c.code == ' ') continue;
        }
        if (c.code >= 0x2500 && paintBoxGlyph(p, QRectF(at, m_cell), c.code, color)) continue;

        auto &f = face(flags);
        auto known = f.glyphs.constFind(c.code);
        if (known == f.glyphs.constEnd()) {
            const auto found = f.raw.glyphIndexesForString(QString::fromUcs4(&c.code, 1));
            known = f.glyphs.insert(c.code, found.value(0));
        }
        if (*known == 0 || c.mark) {
            paintGlyph(p, c, at, color);
            continue;
        }
        if (font != &f || pen != color) {
            flush();
            font = &f;
            pen = color;
        }
        glyphs << *known;
        places << QPointF(at.x(), y + m_baseline);
    }
    flush();
}

void TerminalItem::paintGlyph(QPainter &p, const Cell &cell, QPointF at, QColor color)
{
    QString s = QString::fromUcs4(&cell.code, 1);
    if (cell.mark) s += QString::fromUcs4(&cell.mark, 1);
    p.setFont(face(cell.style.flags).font);
    p.setPen(color);
    // One that is too wide, as some emoji, is made smaller.
    const double room = m_cell.width() * cell.width, wide = QFontMetricsF(p.font()).horizontalAdvance(s);
    if (wide > room + 1) {
        p.save();
        p.translate(at.x(), at.y() + m_baseline);
        p.scale(room / wide, room / wide);
        p.drawText(QPointF(0, 0), s);
        p.restore();
    } else {
        p.drawText(QPointF(at.x() + (room - wide) / 2, at.y() + m_baseline), s);
    }
}

void TerminalItem::paintCursor(QPainter &p)
{
    const auto &screen = m_session->screen();
    const auto &look = m_settings->profile();
    const auto at = screen.cursor();
    const auto &cell = screen.line(at.row).cells[std::size_t(at.x)];
    QRectF r(kPadding.left() + at.x * m_cell.width(), yOf(at.row), m_cell.width() * std::max<int>(cell.width, 1), m_cell.height());
    const QColor color = QColor::fromRgb(look.cursor);
    if (!m_composing.isEmpty()) {
        // What an input method has not given us yet
        p.setFont(m_faces[0].font);
        r.setWidth(QFontMetricsF(p.font()).horizontalAdvance(m_composing));
        p.fillRect(r, QColor::fromRgb(look.background));
        p.setPen(QColor::fromRgb(look.foreground));
        p.drawText(QPointF(r.x(), r.y() + m_baseline), m_composing);
        p.fillRect(QRectF(r.x(), r.bottom() - 1, r.width(), 1), p.pen().color());
        return;
    }
    if (!screen.cursorVisible()) return;
    if (!m_active) {
        p.setPen(QPen(color, 1));
        p.setBrush(Qt::NoBrush);
        p.drawRect(r.adjusted(0.5, 0.5, -0.5, -0.5));
        return;
    }
    auto shape = screen.cursorShape();
    if (shape == Screen::CursorShape::Default) shape = m_settings->cursor();
    if (shape == Screen::CursorShape::Bar) return p.fillRect(QRectF(r.x(), r.y(), 2, r.height()), color);
    if (shape == Screen::CursorShape::Underline) return p.fillRect(QRectF(r.x(), r.bottom() - 2, r.width(), 2), color);
    p.fillRect(r, color);
    // The character below it again, in the colour of the background.
    if (cell.code > ' ' && !(cell.style.flags & CellStyle::Invisible)) {
        const QColor under = QColor::fromRgb(look.background);
        if (cell.code < 0x2500 || !paintBoxGlyph(p, QRectF(r.topLeft(), m_cell), cell.code, under)) paintGlyph(p, cell, r.topLeft(), under);
    }
}

void TerminalItem::paintRange(QPainter &p, const SkalSession::Range &r, QColor color) const
{
    const auto &screen = m_session->screen();
    const qint64 top = m_session->top();
    for (qint64 row = std::max(r.first.row, top); row <= std::min(r.second.row, top + screen.rows() - 1); ++row) {
        const int from = row == r.first.row ? r.first.x : 0, to = row == r.second.row ? std::min(r.second.x, screen.columns()) : screen.columns();
        if (to > from) p.fillRect(QRectF(kPadding.left() + from * m_cell.width(), yOf(row), (to - from) * m_cell.width(), m_cell.height()), color);
    }
}

// MARK: keys

void TerminalItem::keyPressEvent(QKeyEvent *e)
{
    if (m_window) m_window->key(*e);
    e->accept();
}

void TerminalItem::inputMethodEvent(QInputMethodEvent *e)
{
    m_composing = e->preeditString();
    if (m_session && !e->commitString().isEmpty()) m_session->type(e->commitString().toUtf8());
    update();
    e->accept();
}

QVariant TerminalItem::inputMethodQuery(Qt::InputMethodQuery query) const
{
    switch (query) {
    case Qt::ImEnabled: return true;
    case Qt::ImHints: return int(Qt::ImhNoAutoUppercase | Qt::ImhNoPredictiveText);
    case Qt::ImCursorRectangle: {
        if (!m_session) return {};
        const auto at = m_session->screen().cursor();
        return QRectF(QPointF(kPadding.left() + at.x * m_cell.width(), yOf(at.row)), m_cell);
    }
    default: return QQuickPaintedItem::inputMethodQuery(query);
    }
}

// MARK: mouse

CellPos TerminalItem::cellAt(QPointF at, bool between) const
{
    const auto &screen = m_session->screen();
    const int y = std::clamp(int(std::floor((at.y() - kPadding.top()) / m_cell.height())), 0, screen.rows() - 1);
    const double x = (at.x() - kPadding.left()) / m_cell.width();
    const qint64 row = m_session->top() + y;
    int column = std::clamp(int(std::floor(between ? x + 0.5 : x)), 0, between ? screen.columns() : screen.columns() - 1);
    // Not through the middle of a wide character.
    if (const auto &cells = screen.line(row).cells; column > 0 && column < screen.columns() && cells[std::size_t(column)].width == 0) --column;
    return {row, column};
}

bool TerminalItem::toProgram(Qt::KeyboardModifiers mods) const
{
    return m_session->screen().mouse() != Screen::Mouse::None && !(mods & Qt::ShiftModifier) && !m_session->over();
}

void TerminalItem::report(std::optional<Screen::Button> button, Screen::Act act, QPointF at, Qt::KeyboardModifiers mods)
{
    const auto cell = cellAt(at);
    const auto bytes = m_session->screen().mouseReport(button, act, cell.x, int(cell.row - m_session->top()), mods);
    if (!bytes.isEmpty()) m_session->send(bytes);
}

SkalSession::Range TerminalItem::unitAt(QPointF at) const
{
    const auto &screen = m_session->screen();
    const auto cell = cellAt(at);
    if (m_selecting == Selecting::Words) return screen.wordAt(cell).value_or(SkalSession::Range{cell, {cell.row, cell.x + 1}});
    if (m_selecting == Selecting::Lines) {
        qint64 from = cell.row, to = cell.row;
        while (from > screen.firstRow() && screen.line(from).wrapped) --from;
        while (to + 1 < screen.endRow() && screen.line(to + 1).wrapped) ++to;
        return {{from, 0}, {to, screen.columns()}};
    }
    const auto edge = cellAt(at, true);
    return {edge, edge};
}

void TerminalItem::mousePressEvent(QMouseEvent *e)
{
    if (!m_session) return;
    emit pressed();
    const auto mods = e->modifiers();
    if (toProgram(mods)) {
        const auto b = e->button() == Qt::LeftButton ? Screen::Left : e->button() == Qt::RightButton ? Screen::Right : Screen::Middle;
        m_reported = b;
        m_hover = cellAt(e->position());
        return report(b, Screen::Act::Press, e->position(), mods);
    }
    if (e->button() == Qt::RightButton) {
        emit menuWanted(e->position(), m_session->linkAt(cellAt(e->position())));
        return;
    }
    if (e->button() == Qt::MiddleButton) {
        if (const QString text = m_session->selectedText(); !text.isEmpty()) m_session->paste(text);
        return;
    }
    if (e->button() != Qt::LeftButton) return;
    const bool again = m_clickTime.isValid() && m_clickTime.elapsed() < QGuiApplication::styleHints()->mouseDoubleClickInterval() && (e->position() - m_pressAt).manhattanLength() < 6;
    m_clicks = again ? m_clicks % 3 + 1 : 1;
    m_clickTime.start();
    m_pressAt = m_dragAt = e->position();
    m_moved = false;
    m_selecting = m_clicks == 1 ? Selecting::Characters : m_clicks == 2 ? Selecting::Words : Selecting::Lines;
    if (mods & Qt::ShiftModifier && m_session->selection()) {
        // The nearer end of what is selected goes here.
        const auto [a, b] = *m_session->selection();
        const auto at = cellAt(e->position(), true);
        const auto far = at < a || (at < b && at.row - a.row < b.row - at.row) ? b : a;
        m_anchor = {far, far};
        m_moved = true;
        return extend(e->position());
    }
    m_anchor = unitAt(e->position());
    if (m_selecting == Selecting::Characters) m_session->clearSelection();
    else m_session->select(m_anchor.first, m_anchor.second);
}

void TerminalItem::extend(QPointF to)
{
    if (!m_session || m_selecting == Selecting::No) return;
    m_dragAt = to;
    const int beyond = to.y() < 0 ? -1 : to.y() > height() ? 1 : 0;
    if (beyond) m_session->scrollBy(beyond);
    if (beyond && !m_scroll.isActive()) m_scroll.start();
    if (!beyond) m_scroll.stop();
    const auto unit = unitAt(to);
    const auto a = std::min(m_anchor.first, unit.first), b = std::max(m_anchor.second, unit.second);
    a == b ? m_session->clearSelection() : m_session->select(a, b);
}

void TerminalItem::mouseMoveEvent(QMouseEvent *e)
{
    if (!m_session) return;
    if (m_reported) {
        if (const auto cell = cellAt(e->position()); cell != m_hover) {
            m_hover = cell;
            report(m_reported, Screen::Act::Motion, e->position(), e->modifiers());
        }
        return;
    }
    if (m_selecting == Selecting::No) return;
    if (!m_moved && (e->position() - m_pressAt).manhattanLength() < 3) return;
    m_moved = true;
    extend(e->position());
}

void TerminalItem::mouseReleaseEvent(QMouseEvent *e)
{
    if (!m_session) return;
    if (m_reported) {
        report(*m_reported, Screen::Act::Release, e->position(), e->modifiers());
        m_reported.reset();
        return;
    }
    if (e->button() != Qt::LeftButton) return;
    const bool click = m_clicks == 1 && !m_moved;
    mouseUngrabEvent();
    if (click && e->modifiers() & (Qt::ControlModifier | Qt::MetaModifier))
        if (const QString link = m_session->linkAt(cellAt(e->position())); !link.isEmpty()) emit linkWanted(link);
}

void TerminalItem::mouseUngrabEvent()
{
    m_selecting = Selecting::No;
    m_scroll.stop();
}

void TerminalItem::hoverMoveEvent(QHoverEvent *e)
{
    if (!m_session) return;
    const auto cell = cellAt(e->position());
    if (toProgram(e->modifiers()) && cell != m_hover) report({}, Screen::Act::Motion, e->position(), e->modifiers());
    m_hover = cell;
    const bool link = e->modifiers() & (Qt::ControlModifier | Qt::MetaModifier) && !m_session->linkAt(cell).isEmpty();
    setCursor(link ? Qt::PointingHandCursor : toProgram(e->modifiers()) ? Qt::ArrowCursor : Qt::IBeamCursor);
}

void TerminalItem::wheelEvent(QWheelEvent *e)
{
    if (!m_session) return;
    const auto pixels = e->pixelDelta();
    m_wheel += pixels.isNull() ? e->angleDelta().y() / 120.0 * 3 : pixels.y() / m_cell.height();
    const int rows = int(m_wheel);
    m_wheel -= rows;
    e->accept();
    if (rows == 0) return;
    const auto &screen = m_session->screen();
    if (toProgram(e->modifiers())) {
        for (int i = 0; i < std::abs(rows); ++i) report(rows > 0 ? Screen::WheelUp : Screen::WheelDown, Screen::Act::Press, e->position(), e->modifiers());
    } else if (screen.otherScreen() && screen.wheelIsArrows()) {
        QByteArray keys;
        for (int i = 0; i < std::abs(rows); ++i) keys += QByteArray(screen.cursorKeysApp() ? "\x1bO" : "\x1b[") + (rows > 0 ? 'A' : 'B');
        m_session->send(keys);
    } else {
        m_session->scrollBy(-rows);
    }
}

} // namespace nexit
