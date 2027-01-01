#include "terminal_item.h"

#include <QPainter>
#include <QPainterPath>

#include <algorithm>
#include <array>
#include <cmath>

namespace nexit {

namespace {

/// The weight of the arms: 1 light, 2 heavy, 3 double.
struct Arms {
    char32_t code;
    int left, right, up, down;
};

constexpr Arms kArms[] = {
    {0x2500, 1, 1, 0, 0}, {0x2501, 2, 2, 0, 0}, {0x2502, 0, 0, 1, 1}, {0x2503, 0, 0, 2, 2}, {0x250c, 0, 1, 0, 1}, {0x250f, 0, 2, 0, 2},
    {0x2510, 1, 0, 0, 1}, {0x2513, 2, 0, 0, 2}, {0x2514, 0, 1, 1, 0}, {0x2517, 0, 2, 2, 0}, {0x2518, 1, 0, 1, 0}, {0x251b, 2, 0, 2, 0},
    {0x251c, 0, 1, 1, 1}, {0x2523, 0, 2, 2, 2}, {0x2524, 1, 0, 1, 1}, {0x252b, 2, 0, 2, 2}, {0x252c, 1, 1, 0, 1}, {0x2533, 2, 2, 0, 2},
    {0x2534, 1, 1, 1, 0}, {0x253b, 2, 2, 2, 0}, {0x253c, 1, 1, 1, 1}, {0x254b, 2, 2, 2, 2}, {0x2550, 3, 3, 0, 0}, {0x2551, 0, 0, 3, 3},
    {0x2554, 0, 3, 0, 3}, {0x2557, 3, 0, 0, 3}, {0x255a, 0, 3, 3, 0}, {0x255d, 3, 0, 3, 0}, {0x2560, 0, 3, 3, 3}, {0x2563, 3, 0, 3, 3},
    {0x2566, 3, 3, 0, 3}, {0x2569, 3, 3, 3, 0}, {0x256c, 3, 3, 3, 3}, {0x2574, 1, 0, 0, 0}, {0x2575, 0, 0, 1, 0}, {0x2576, 0, 1, 0, 0},
    {0x2577, 0, 0, 0, 1}, {0x2578, 2, 0, 0, 0}, {0x2579, 0, 0, 2, 0}, {0x257a, 0, 2, 0, 0}, {0x257b, 0, 0, 0, 2},
};

void paintBlock(QPainter &p, const QRectF &cell, char32_t code, QColor color)
{
    const auto part = [&](double l, double t, double r, double b) {
        const auto x = [&](double k) { return cell.left() + std::round(cell.width() * k); };
        const auto y = [&](double k) { return cell.top() + std::round(cell.height() * k); };
        p.fillRect(QRectF(QPointF(x(l), y(t)), QPointF(x(r), y(b))), color);
    };
    if (code == 0x2580) return part(0, 0, 1, 0.5);
    if (code <= 0x2588) return part(0, 1 - (code - 0x2580) / 8.0, 1, 1);
    if (code <= 0x258f) return part(0, 0, (0x2590 - code) / 8.0, 1);
    if (code == 0x2590) return part(0.5, 0, 1, 1);
    if (code <= 0x2593) {
        color.setAlphaF(color.alphaF() * float(code - 0x2590) / 4);
        return part(0, 0, 1, 1);
    }
    if (code == 0x2594) return part(0, 0, 1, 1 / 8.0);
    if (code == 0x2595) return part(7 / 8.0, 0, 1, 1);
    // Quadrants: upper left 1, upper right 2, lower left 4, lower right 8
    constexpr std::array quadrants{4, 8, 1, 13, 9, 7, 11, 2, 6, 14};
    const int q = quadrants[code - 0x2596];
    if (q & 1) part(0, 0, 0.5, 0.5);
    if (q & 2) part(0.5, 0, 1, 0.5);
    if (q & 4) part(0, 0.5, 0.5, 1);
    if (q & 8) part(0.5, 0.5, 1, 1);
}

} // namespace

bool paintBoxGlyph(QPainter &p, const QRectF &cell, char32_t code, QColor color)
{
    if (code < 0x2500 || (code > 0x259f && (code < 0xe0b0 || code > 0xe0b3))) return false;
    const double light = std::clamp(std::round(cell.height() / 14), 1.0, 8.0);

    const auto stroke = [&](const QPainterPath &path) {
        p.save();
        p.setRenderHint(QPainter::Antialiasing);
        p.strokePath(path, QPen(color, light, Qt::SolidLine, Qt::FlatCap, Qt::MiterJoin));
        p.restore();
    };

    if (code >= 0xe0b0) {
        const bool right = code < 0xe0b2; // points right
        const double a = right ? cell.left() : cell.right(), b = right ? cell.right() : cell.left();
        QPainterPath path(QPointF(a, cell.top()));
        path.lineTo(b, cell.center().y());
        path.lineTo(a, cell.bottom());
        if (code % 2) {
            stroke(path);
        } else {
            p.save();
            p.setRenderHint(QPainter::Antialiasing);
            p.fillPath(path, color);
            p.restore();
        }
        return true;
    }
    if (code >= 0x2580) {
        paintBlock(p, cell, code, color);
        return true;
    }

    const double cx = cell.left() + std::floor(cell.width() / 2), cy = cell.top() + std::floor(cell.height() / 2);
    if (code >= 0x256d && code <= 0x2570) { // round corners
        const bool right = code == 0x256d || code == 0x2570, down = code <= 0x256e;
        const double x = cx + light / 2, y = cy + light / 2, r = std::min(cell.width(), cell.height()) / 2 - light / 2;
        QPainterPath path(QPointF(x, down ? cell.bottom() : cell.top()));
        path.lineTo(x, y + (down ? r : -r));
        path.quadTo(x, y, x + (right ? r : -r), y);
        path.lineTo(right ? cell.right() : cell.left(), y);
        stroke(path);
        return true;
    }

    const auto *arms = std::ranges::find(kArms, code, &Arms::code);
    if (arms == std::end(kArms)) return false;
    const auto [_, l, r, u, d] = *arms;
    const auto across = [&](double from, double to, double y, double thick) { p.fillRect(QRectF(from, y, to - from, thick), color); };
    const auto along = [&](double from, double to, double x, double thick) { p.fillRect(QRectF(x, from, thick, to - from), color); };
    if (std::max({l, r, u, d}) == 3) {
        // Two lines side by side; the inner one stops where a double arm leaves.
        const double x1 = cx - light, x2 = cx + light, y1 = cy - light, y2 = cy + light;
        if (l == 3) {
            across(cell.left(), (u == 3 ? x1 : x2) + light, y1, light);
            across(cell.left(), (d == 3 ? x1 : x2) + light, y2, light);
        }
        if (r == 3) {
            across(u == 3 ? x2 : x1, cell.right(), y1, light);
            across(d == 3 ? x2 : x1, cell.right(), y2, light);
        }
        if (u == 3) {
            along(cell.top(), (l == 3 ? y1 : y2) + light, x1, light);
            along(cell.top(), (r == 3 ? y1 : y2) + light, x2, light);
        }
        if (d == 3) {
            along(l == 3 ? y2 : y1, cell.bottom(), x1, light);
            along(r == 3 ? y2 : y1, cell.bottom(), x2, light);
        }
        return true;
    }
    if (l) across(cell.left(), cx + light, cy, light * l);
    if (r) across(cx, cell.right(), cy, light * r);
    if (u) along(cell.top(), cy + light, cx, light * u);
    if (d) along(cy, cell.bottom(), cx, light * d);
    return true;
}

} // namespace nexit
