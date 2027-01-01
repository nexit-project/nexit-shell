#include "glass.h"

#include <QQuickWindow>

#include <algorithm>
#include <optional>
#include <set>

namespace nexit {

namespace {
std::set<GlassCover *> covers;
std::set<GlassProbe *> probes;

/// Where `item` is in the window; nothing when it is not painted.
std::optional<QRectF> visibleRect(const QQuickItem *item)
{
    if (!item->isVisible() || item->width() <= 0 || item->height() <= 0) return std::nullopt;
    for (const auto *p = item; p; p = p->parentItem())
        if (p->opacity() <= 0) return std::nullopt;
    return item->mapRectToScene(QRectF(0, 0, item->width(), item->height()));
}
} // namespace

GlassCover::GlassCover(QQuickItem *parent) : QQuickItem(parent) { covers.insert(this); }
GlassCover::~GlassCover() { covers.erase(this); }

GlassProbe::GlassProbe(QQuickItem *parent) : QQuickItem(parent) { probes.insert(this); }
GlassProbe::~GlassProbe() { probes.erase(this); }

void GlassProbe::itemChange(ItemChange change, const ItemChangeData &data)
{
    if (change == ItemSceneChange) {
        disconnect(m_frame);
        if (data.window) m_frame = connect(data.window, &QQuickWindow::afterAnimating, this, &GlassProbe::look);
    }
    QQuickItem::itemChange(change, data);
}

void GlassProbe::look()
{
    const auto rect = visibleRect(this);
    if (!rect) return;
    if (*rect != m_rect) {
        m_rect = *rect;
        emit sceneRectChanged();
    }
    const bool covered = std::ranges::any_of(covers, [&](const GlassCover *c) {
        if (c->window() != window()) return false;
        const auto r = visibleRect(c);
        const double m = c->margin();
        return r && r->adjusted(-m, -m, m, m).intersects(*rect);
    });
    // Other glass; a submenu lies on the edge of its menu.
    const bool onGlass = std::ranges::any_of(probes, [&](const GlassProbe *p) {
        if (p == this || p->window() != window() || p->m_bare) return false;
        const auto r = visibleRect(p);
        return r && r->adjusted(6, 6, -6, -6).intersects(*rect);
    });
    if (const bool bare = !covered && !onGlass; bare != m_bare) {
        m_bare = bare;
        emit bareChanged();
    }
}

} // namespace nexit
