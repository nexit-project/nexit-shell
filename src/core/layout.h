#pragma once

#include <QPointF>
#include <QRectF>

#include <optional>
#include <span>
#include <vector>

/// Pure layout and animation math, kept apart so it can be tested.
namespace nexit {

/// The curves of the motion design, as cubic Béziers from (0,0) to (1,1).
struct Curve {
    double x1, y1, x2, y2;
    [[nodiscard]] double at(double t) const;
};
inline constexpr Curve kEaseIn{0.42, 0, 1, 1};
inline constexpr Curve kEaseInOut{0.42, 0, 0.58, 1};
inline constexpr Curve kEaseOutCubic{0.215, 0.61, 0.355, 1};

/// A damped spring from `from` to `to`, solved exactly, so an interrupted
/// animation keeps its velocity.
class SpringSolution {
public:
    SpringSolution(double stiffness, double dampingRatio, double from, double to, double velocity);
    [[nodiscard]] double x(double seconds) const;
    [[nodiscard]] double dx(double seconds) const;
    [[nodiscard]] bool done(double seconds) const;

private:
    double m_to, m_r, m_w, m_c1, m_c2;
};

/// Where each window goes when spread out by Spread / Overview: aspect ratio
/// and rough order are kept, nothing is scaled up, and the number of rows is
/// chosen so the windows end up as large as possible.
std::vector<QRectF> spreadLayout(std::span<const QRectF> windows, const QRectF &area, double gap = 28);

/// Funnel minimize: for each row of the mesh its left and right end.
/// 0 = the window as it is, 1 = fully inside the target.
inline constexpr int kFunnelRows = 48;
inline constexpr int kFunnelCols = 12;
std::vector<QPointF> funnelMesh(const QRectF &from, const QRectF &to, double progress);

/// Size and feel of the Dock.
struct DockMetrics {
    double iconSize = 54;
    double maxScale = 1.7;
    double gap = 6;
    double padding = 6;
    double separatorWidth = 17;
    double influence = 3; ///< Half-width of the magnification bump, in icons.
    double bottomMargin = 8;

    [[nodiscard]] double barHeight() const { return iconSize + padding * 2; }
    [[nodiscard]] double barRadius() const { return iconSize * 0.225 + padding; }
};

struct DockSlot {
    double left, width, scale;
    [[nodiscard]] double center() const { return left + width / 2; }
    [[nodiscard]] double right() const { return left + width; }
};

struct DockLayoutResult {
    std::vector<DockSlot> slots_;
    double left = 0; ///< Of the magnified content, relative to the resting one.
    double width = 0;
    [[nodiscard]] double right() const { return left + width; }
};

/// `magnifies[i]` is false for separators.
double dockBaseWidth(const std::vector<bool> &magnifies, const DockMetrics &m);
/// Magnification is computed on the resting layout and the row is shifted so
/// that the point under the cursor stays where it is.
DockLayoutResult dockLayout(const std::vector<bool> &magnifies, const DockMetrics &m, std::optional<double> pointerX, double hover);
/// When the Dock would not fit the screen, icons shrink.
DockMetrics dockFitted(const std::vector<bool> &magnifies, DockMetrics m, double maxWidth);

} // namespace nexit
