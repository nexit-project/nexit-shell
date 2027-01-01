#include "client.h"

#include "wayland_shell.h"

#include <QCursor>
#include <QPixmap>
#include <QQmlEngine>
#include <QQuickWindow>
#include <QWaylandBufferRef>
#include <QWaylandClient>
#include <QWaylandDrag>
#include <QWaylandSeat>
#include <QWaylandView>

#include <algorithm>

namespace nexit {

Client::Client(WaylandShell *shell, QWaylandXdgToplevel *toplevel, QWaylandXdgSurface *xdg)
    : shell(shell), toplevel(toplevel), xdg(xdg), pid(xdg->surface()->client()->processId()), m_surface(xdg->surface())
{
    QQmlEngine::setObjectOwnership(this, QQmlEngine::CppOwnership);
    const auto measure = [this] {
        if (!this->xdg || this->xdg->windowGeometry() == m_geometry) return;
        m_geometry = this->xdg->windowGeometry();
        emit geometryChanged();
    };
    connect(xdg, &QWaylandXdgSurface::windowGeometryChanged, this, measure);
    measure();
}

QList<QObject *> Client::popups() const
{
    QList<QObject *> out;
    for (const auto &p : m_popups) out << p.get();
    return out;
}

void Client::setLink(WindowLink *link)
{
    if (m_link || !link) return;
    m_link = link;
    const auto take = [this] {
        m_buttons = m_link->buttons;
        emit barChanged();
    };
    connect(link, &WindowLink::changed, this, take);
    connect(link, &WindowLink::menuWanted, this, &Client::menuWanted);
    take();
}

void Client::menuDone(const QString &id)
{
    if (m_link) m_link->send_menu_done(id);
}

void Client::leave()
{
    m_popups.clear();
    emit popupsChanged();
    emit gone();
}

void Client::addPopup(std::unique_ptr<ClientPopup> popup)
{
    auto *p = popup.get();
    QQmlEngine::setObjectOwnership(p, QQmlEngine::CppOwnership);
    place(*p);
    const auto remove = [this, p] {
        // Its item is using it right now.
        const auto it = std::ranges::find(m_popups, p, [](const auto &x) { return x.get(); });
        if (it == m_popups.end()) return;
        it->release()->deleteLater();
        m_popups.erase(it);
        emit popupsChanged();
    };
    connect(p->popup, &QObject::destroyed, this, remove);
    connect(p->surface, &QWaylandSurface::surfaceDestroyed, this, remove);
    connect(p->xdg, &QWaylandXdgSurface::windowGeometryChanged, p, &ClientPopup::changed);
    m_popups.push_back(std::move(popup));
    emit popupsChanged();
}

/// Keeps a menu on the screen: on the other side of what it belongs to, else
/// moved along.
void Client::place(ClientPopup &p) const
{
    const auto *w = shell->windowById(windowId);
    if (!w) return;
    QPointF origin = w->rect.topLeft() + QPointF(0, shell->barOf(*w));
    QPointF parent;
    for (const auto &other : m_popups)
        if (other->xdg == p.parentXdg) parent = other->position;
    const QRectF screen = shell->screenOf(w->rect).rect.translated(-origin - parent);
    const QSizeF size = p.popup->positionerSize();
    const QRectF anchor = p.popup->anchorRect();
    QRectF r(p.popup->unconstrainedPosition(), size);
    const auto out = [&](const QRectF &a) { return std::pair(a.left() < screen.left() || a.right() > screen.right(), a.top() < screen.top() || a.bottom() > screen.bottom()); };
    if (out(r).first && p.popup->flipConstraints() & Qt::Horizontal) {
        QRectF flipped = r;
        flipped.moveLeft(2 * anchor.center().x() - r.right());
        if (!out(flipped).first) r = flipped;
    }
    if (out(r).second && p.popup->flipConstraints() & Qt::Vertical) {
        QRectF flipped = r;
        flipped.moveTop(2 * anchor.center().y() - r.bottom());
        if (!out(flipped).second) r = flipped;
    }
    r.moveLeft(std::max(screen.left(), std::min(r.left(), screen.right() - r.width())));
    r.moveTop(std::max(screen.top(), std::min(r.top(), screen.bottom() - r.height())));
    p.position = parent + r.topLeft();
    p.popup->sendConfigure(r.toRect());
}

void Client::dismissPopups()
{
    for (auto i = m_popups.size(); i-- > 0;)
        if (m_popups[i]->popup) m_popups[i]->popup->sendPopupDone();
}

// MARK: ClientItem

namespace {
/// What is on top at this point of the scene and takes the mouse: a surface or
/// something of the desktop. Items that only watch the pointer do not count.
QQuickItem *topAt(QQuickItem *in, QPointF p)
{
    if (!in->isVisible() || !in->isEnabled() || (in->clip() && !in->contains(in->mapFromScene(p)))) return nullptr;
    auto items = in->childItems();
    std::ranges::stable_sort(items, {}, &QQuickItem::z);
    for (auto it = items.rbegin(); it != items.rend(); ++it)
        if (auto *found = topAt(*it, p)) return found;
    const bool takes = qobject_cast<ClientItem *>(in) || (in->inherits("QQuickMouseArea") && in->property("enabled").toBool());
    return takes && in->contains(in->mapFromScene(p)) ? in : nullptr;
}
} // namespace

ClientItem::ClientItem(QQuickItem *parent) : QWaylandQuickItem(parent)
{
    setFocusOnClick(false); // the shell says who has the keyboard
    connect(this, &QWaylandQuickItem::surfaceDestroyed, this, [this] { setBufferLocked(true); });
}

void ClientItem::setClient(Client *client)
{
    if (m_client == client) return;
    m_client = client;
    emit clientChanged();
}

void ClientItem::surfaceChangedEvent(QWaylandSurface *now, QWaylandSurface *before)
{
    QWaylandQuickItem::surfaceChangedEvent(now, before);
    if (now) connect(now->compositor()->defaultSeat(), &QWaylandSeat::cursorSurfaceRequested, this, &ClientItem::showCursor, Qt::UniqueConnection);
}

void ClientItem::showCursor(QWaylandSurface *cursor, int x, int y, QWaylandClient *of)
{
    if (!surface() || surface()->client() != of) return;
    if (!cursor) return setCursor(Qt::BlankCursor);
    m_hotspot = {x, y};
    if (m_cursor.surface() != cursor) {
        if (m_cursor.surface()) disconnect(m_cursor.surface(), &QWaylandSurface::redraw, this, nullptr);
        m_cursor.setSurface(cursor);
        connect(cursor, &QWaylandSurface::redraw, this, &ClientItem::takeCursor);
    }
    takeCursor();
}

void ClientItem::takeCursor()
{
    m_cursor.advance();
    const QImage picture = m_cursor.currentBuffer().image();
    if (picture.isNull() || !m_cursor.surface()) return;
    QPixmap pixmap = QPixmap::fromImage(picture);
    pixmap.setDevicePixelRatio(m_cursor.surface()->bufferScale());
    setCursor(QCursor(pixmap, m_hotspot.x(), m_hotspot.y()));
}

void ClientItem::mousePressEvent(QMouseEvent *event)
{
    if (m_client) m_client->shell->pressed(m_client);
    m_dragging = false;
    QWaylandQuickItem::mousePressEvent(event);
}

void ClientItem::mouseMoveEvent(QMouseEvent *event)
{
    if (m_client && m_client->shell->dragging()) {
        // Files over whatever is there. Qt would stop at the first item that
        // has a handler, or at a MouseArea that is turned off.
        auto *to = qobject_cast<ClientItem *>(topAt(window()->contentItem(), event->scenePosition()));
        m_client->shell->compositor()->defaultSeat()->drag()->dragMove(to ? to->surface() : nullptr, to ? to->mapToSurface(to->mapFromScene(event->scenePosition())) : QPointF());
        return;
    }
    const auto *w = m_client && m_client->drag ? m_client->shell->windowById(m_client->windowId) : nullptr;
    if (!w) return QWaylandQuickItem::mouseMoveEvent(event);
    const QPointF at = event->scenePosition();
    if (!m_dragging) {
        m_dragging = true;
        m_from = m_last = at;
        m_start = w->rect;
        return;
    }
    const auto [sx, sy] = *m_client->drag;
    if (sx || sy) m_client->shell->resizeFrom(w->id, m_start, sx, sy, at - m_from);
    else m_client->shell->dragWindow(w->id, at - m_last, at);
    m_last = at;
}

void ClientItem::mouseReleaseEvent(QMouseEvent *event)
{
    if (m_client && m_client->drag) {
        m_client->drag.reset();
        if (m_dragging) m_client->shell->endDrag(m_client->windowId);
        m_dragging = false;
    }
    QWaylandQuickItem::mouseReleaseEvent(event);
}

} // namespace nexit
