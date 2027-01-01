#include "types.h"

#include <algorithm>
#include <cmath>

namespace nexit {

namespace {
double fit(double v, double lo, double hi) { return std::max(lo, std::min(hi, v)); }
} // namespace

QRectF SizeLimits::resize(const QRectF &r, int sx, int sy, QPointF d, double top) const
{
    double l = r.left(), t = r.top(), rr = r.right(), b = r.bottom();
    if (sx < 0) l = rr - fit(r.width() - d.x(), min.width(), max.width());
    if (sx > 0) rr = l + fit(r.width() + d.x(), min.width(), max.width());
    if (sy < 0) t = b - fit(r.height() - d.y(), min.height(), std::min(max.height(), b - top));
    if (sy > 0) b = t + fit(r.height() + d.y(), min.height(), max.height());
    return {QPointF(l, t), QPointF(rr, b)};
}

QRectF SnapZone::within(const QRectF &area, const SizeLimits &limits) const
{
    const double halfW = std::floor(area.width() / 2), halfH = std::floor(area.height() / 2);
    const double w = fit(x < 0 ? halfW : area.width() - halfW, limits.min.width(), limits.max.width());
    const double h = fit(y == 0 ? area.height() : y < 0 ? halfH : area.height() - halfH, limits.min.height(), limits.max.height());
    // The title bar stays in reach, whatever the size.
    return {x < 0 ? area.left() : std::max(area.left(), area.right() - w),
            y > 0 ? std::max(area.top(), area.bottom() - h) : area.top(), w, h};
}

QString SnapZone::name() const
{
    const QString side = x < 0 ? QStringLiteral("Left") : QStringLiteral("Right");
    if (y == 0) return side.toLower();
    return (y < 0 ? QStringLiteral("top") : QStringLiteral("bottom")) + side;
}

} // namespace nexit
