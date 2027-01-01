#include "layout.h"

#include <algorithm>
#include <cmath>
#include <numbers>
#include <numeric>
#include <ranges>

namespace nexit {

namespace {
double unit(double v) { return std::clamp(v, 0.0, 1.0); }
} // namespace

double Curve::at(double t) const
{
    if (t <= 0) return 0;
    if (t >= 1) return 1;
    const auto cubic = [](double a, double b, double m) { return 3 * a * (1 - m) * (1 - m) * m + 3 * b * (1 - m) * m * m + m * m * m; };
    double lo = 0, hi = 1;
    for (int i = 0; i < 32; ++i) {
        const double mid = (lo + hi) / 2;
        (cubic(x1, x2, mid) < t ? lo : hi) = mid;
    }
    return cubic(y1, y2, (lo + hi) / 2);
}

// ── spring (mass 1, underdamped) ────────────────────────────────────────────

SpringSolution::SpringSolution(double stiffness, double ratio, double from, double to, double velocity)
    : m_to(to), m_r(-ratio * std::sqrt(stiffness)), m_w(std::sqrt(stiffness * (1 - ratio * ratio))), m_c1(from - to),
      m_c2((velocity - m_r * m_c1) / m_w)
{
}

double SpringSolution::x(double t) const
{
    return m_to + std::exp(m_r * t) * (m_c1 * std::cos(m_w * t) + m_c2 * std::sin(m_w * t));
}

double SpringSolution::dx(double t) const
{
    const double p = std::exp(m_r * t), c = std::cos(m_w * t), s = std::sin(m_w * t);
    return p * (m_c2 * m_w * c - m_c1 * m_w * s) + m_r * p * (m_c2 * s + m_c1 * c);
}

bool SpringSolution::done(double t) const { return std::abs(x(t) - m_to) < 1e-3 && std::abs(dx(t)) < 1e-3; }

// ── Spread ──────────────────────────────────────────────────────────────────

std::vector<QRectF> spreadLayout(std::span<const QRectF> windows, const QRectF &area, double gap)
{
    const int n = static_cast<int>(windows.size());
    if (n == 0) return {};
    using Rows = std::vector<std::vector<int>>;

    // By vertical center, then horizontal within each row.
    std::vector<int> order(n);
    std::iota(order.begin(), order.end(), 0);
    std::ranges::stable_sort(order, [&](int a, int b) {
        const QPointF p = windows[a].center(), q = windows[b].center();
        return p.y() != q.y() ? p.y() < q.y() : p.x() < q.x();
    });
    const auto split = [&](int rows) {
        const int perRow = (n + rows - 1) / rows;
        Rows out;
        for (int i = 0; i < n; i += perRow) {
            std::vector<int> row(order.begin() + i, order.begin() + std::min(n, i + perRow));
            std::ranges::stable_sort(row, {}, [&](int k) { return windows[k].center().x(); });
            out.push_back(std::move(row));
        }
        return out;
    };
    const auto widthOf = [&](const std::vector<int> &row) {
        return std::accumulate(row.begin(), row.end(), 0.0, [&](double s, int i) { return s + windows[i].width(); });
    };
    const auto heightOf = [&](const std::vector<int> &row) {
        return std::ranges::max(row | std::views::transform([&](int i) { return windows[i].height(); }));
    };
    // One scale, so that every row fits the width and all rows the height.
    const auto scaleFor = [&](const Rows &rows) {
        double s = 1, h = 0;
        for (const auto &row : rows) {
            if (const double w = widthOf(row); w > 0) s = std::min(s, (area.width() - gap * static_cast<double>(row.size() + 1)) / w);
            h += heightOf(row);
        }
        if (h > 0) s = std::min(s, (area.height() - gap * static_cast<double>(rows.size() + 1)) / h);
        return std::max(s, 0.02);
    };

    Rows best = split(1);
    double s = scaleFor(best);
    for (int r = 2; r <= n; ++r) {
        Rows rows = split(r);
        if (static_cast<int>(rows.size()) != r) continue;
        if (const double k = scaleFor(rows); k > s + 1e-6) {
            best = std::move(rows);
            s = k;
        }
    }

    double total = gap * static_cast<double>(best.size() - 1);
    for (const auto &row : best) total += heightOf(row) * s;
    double y = area.top() + (area.height() - total) / 2;
    std::vector<QRectF> out(n);
    for (const auto &row : best) {
        const double rowH = heightOf(row) * s;
        double x = area.left() + (area.width() - widthOf(row) * s - gap * static_cast<double>(row.size() - 1)) / 2;
        for (const int i : row) {
            const double w = windows[i].width() * s, h = windows[i].height() * s;
            out[i] = {x, y + (rowH - h) / 2, w, h};
            x += w + gap;
        }
        y += rowH + gap;
    }
    return out;
}

// ── Funnel ──────────────────────────────────────────────────────────────────

std::vector<QPointF> funnelMesh(const QRectF &from, const QRectF &to, double p)
{
    p = unit(p);
    // The funnel closes during the first 45%; lower rows start earlier, so the
    // bottom leads.
    const double pinch = kEaseInOut.at(unit(p / 0.45));
    const double depth = to.top() - from.top();
    std::vector<QPointF> out;
    out.reserve((kFunnelRows + 1) * 2);
    for (int i = 0; i <= kFunnelRows; ++i) {
        const double v = static_cast<double>(i) / kFunnelRows;
        const double s = kEaseInOut.at(unit((p - 0.10 - 0.25 * (1 - v)) / 0.65));
        const double y = std::lerp(from.top() + v * from.height(), to.top() + v * to.height(), s);
        const double e = depth <= 0 ? 1 : unit((y - from.top()) / depth);
        const double w = std::max(pinch * e * e * (3 - 2 * e), s);
        out.emplace_back(std::lerp(from.left(), to.left(), w), y);
        out.emplace_back(std::lerp(from.right(), to.right(), w), y);
    }
    return out;
}

// ── Dock ────────────────────────────────────────────────────────────────────

namespace {
double slotBase(bool magnifies, const DockMetrics &m) { return magnifies ? m.iconSize + m.gap : m.separatorWidth; }

/// Cosine bump: 1 at the cursor, 0 `influence` icons away.
double scaleAt(double distance, const DockMetrics &m, double hover)
{
    const double range = m.iconSize * m.influence;
    if (distance >= range) return 1;
    return 1 + (m.maxScale - 1) * (std::cos(std::numbers::pi * distance / range) + 1) / 2 * hover;
}
} // namespace

double dockBaseWidth(const std::vector<bool> &kinds, const DockMetrics &m)
{
    return std::accumulate(kinds.begin(), kinds.end(), 0.0, [&](double s, bool k) { return s + slotBase(k, m); });
}

DockLayoutResult dockLayout(const std::vector<bool> &kinds, const DockMetrics &m, std::optional<double> pointerX, double hover)
{
    const bool active = pointerX && hover > 0;
    const double p = active ? std::clamp(*pointerX, 0.0, dockBaseWidth(kinds, m)) : 0;
    DockLayoutResult out;
    double base = 0, grown = 0;
    std::optional<double> mapped; // where the point under the cursor went
    for (std::size_t i = 0; i < kinds.size(); ++i) {
        const double bw = slotBase(kinds[i], m);
        const double s = active && kinds[i] ? scaleAt(std::abs(*pointerX - (base + bw / 2)), m, hover) : 1;
        const double w = kinds[i] ? m.iconSize * s + m.gap : m.separatorWidth;
        if (active && !mapped && (p <= base + bw || i + 1 == kinds.size())) mapped = grown + unit((p - base) / bw) * w;
        out.slots_.push_back({grown, w, s});
        base += bw;
        grown += w;
    }
    out.left = mapped ? p - *mapped : 0;
    out.width = grown;
    for (auto &s : out.slots_) s.left += out.left;
    return out;
}

DockMetrics dockFitted(const std::vector<bool> &kinds, DockMetrics m, double maxWidth)
{
    const double available = maxWidth - 24 - m.padding * 2;
    if (dockBaseWidth(kinds, m) <= available) return m;
    const auto icons = static_cast<double>(std::ranges::count(kinds, true));
    const double separators = (static_cast<double>(kinds.size()) - icons) * m.separatorWidth;
    m.iconSize = std::clamp((available - separators) / icons - m.gap, 16.0, m.iconSize);
    return m;
}

} // namespace nexit
