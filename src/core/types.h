#pragma once

#include <QPointF>
#include <QRectF>
#include <QSizeF>
#include <QString>
#include <QStringList>

#include <array>
#include <limits>
#include <optional>
#include <vector>

namespace nexit {

inline constexpr double kInfinity = std::numeric_limits<double>::infinity();

enum class AppRunState { Launching, Running };

/// Direction of Super + arrow.
enum class Direction { Left, Right, Up, Down };

/// How small and how large a window may get, its title bar included.
struct SizeLimits {
    QSizeF min{380, 260};
    QSizeF max{kInfinity, kInfinity};

    /// A window that cannot be resized: no grips, no zoom.
    [[nodiscard]] bool fixed() const { return max.width() <= min.width() && max.height() <= min.height(); }

    /// `r` with the edge or corner (`sx`, `sy`) dragged by `d`. The opposite
    /// edge stays where it is and the top not above `top`.
    [[nodiscard]] QRectF resize(const QRectF &r, int sx, int sy, QPointF d, double top = -kInfinity) const;
};

/// The half or quarter of a screen a window is snapped to.
struct SnapZone {
    int x = -1; ///< Side of the screen: -1 left, 1 right.
    int y = 0;  ///< -1 top, 0 the full height, 1 bottom.

    bool operator==(const SnapZone &) const = default;

    /// This part of `area`. A window that cannot get so small, or so large,
    /// stays in the outer corner.
    [[nodiscard]] QRectF within(const QRectF &area, const SizeLimits &limits = {{0, 0}}) const;
    [[nodiscard]] QString name() const;
};

/// A top-level window (an xdg_toplevel once the Wayland backend exists).
///
/// The UI compares the previous and the current state and animates the
/// transition, so a backend only has to report state.
struct ShellWindow {
    int id = 0;
    QString appId;
    QString title;
    QRectF rect; ///< Last committed geometry, in desktop coordinates.
    int workspace = 0;
    bool minimized = false;
    bool zoomed = false;     ///< Filling the work area.
    bool fullscreen = false; ///< Covering the whole screen; Pane and Dock hide.
    std::optional<QRectF> restoreRect; ///< To go back to from zoom, fullscreen or snap.
    std::optional<SnapZone> snap;

    bool operator==(const ShellWindow &) const = default;

    /// A geometry change the UI should animate (vs. follow a drag 1:1).
    [[nodiscard]] bool modeDiffers(const ShellWindow &o) const
    {
        return zoomed != o.zoomed || fullscreen != o.fullscreen || snap != o.snap;
    }
};

/// Where a dragged window goes when it is let go: a zone, or (none) all of the
/// work area.
struct SnapPreview {
    int windowId = 0;
    std::optional<SnapZone> zone;
    QRectF rect;

    bool operator==(const SnapPreview &) const = default;
};

/// A monitor and its place on the desktop, which spans all of them.
struct ShellScreen {
    QString name;
    QRectF rect;
    bool primary = false; ///< Has Pane, Dock and dialogs.

    bool operator==(const ShellScreen &) const = default;
};

} // namespace nexit
