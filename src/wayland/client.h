#pragma once

#include <QElapsedTimer>
#include <QPointer>
#include <QWaylandQuickItem>
#include <QWaylandView>
#include <QWaylandXdgShell>
#include <QtQmlIntegration/qqmlintegration.h>

#include <memory>
#include <optional>
#include <vector>

namespace nexit {

class WaylandShell;

/// A menu, list or tip a program opened.
class ClientPopup : public QObject {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(QWaylandSurface *surface MEMBER surface CONSTANT)
    Q_PROPERTY(QPointF position MEMBER position NOTIFY changed) ///< In the contents of the window.
    Q_PROPERTY(QRect geometry READ geometry NOTIFY changed)     ///< The part of the surface that counts.

public:
    QPointer<QWaylandXdgPopup> popup;
    QPointer<QWaylandXdgSurface> xdg, parentXdg;
    QWaylandSurface *surface = nullptr;
    QPointF position;
    [[nodiscard]] QRect geometry() const { return xdg ? xdg->windowGeometry() : QRect(); }

signals:
    void changed();
};

/// The program's side of a window.
class Client : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("made by the shell")
    Q_PROPERTY(QWaylandSurface *surface READ surface NOTIFY gone)
    Q_PROPERTY(QRect geometry READ geometry NOTIFY geometryChanged)
    Q_PROPERTY(QList<QObject *> popups READ popups NOTIFY popupsChanged)

public:
    Client(WaylandShell *shell, QWaylandXdgToplevel *toplevel, QWaylandXdgSurface *xdg);

    [[nodiscard]] QWaylandSurface *surface() const { return m_surface; }
    /// Without the shadow some programs draw around themselves.
    [[nodiscard]] QRect geometry() const { return m_geometry; }
    [[nodiscard]] QList<QObject *> popups() const;

    /// Keeps what is in the window for its last animation.
    void leave();
    void addPopup(std::unique_ptr<ClientPopup> popup);
    void dismissPopups();

    WaylandShell *shell;
    QPointer<QWaylandXdgToplevel> toplevel;
    QPointer<QWaylandXdgSurface> xdg;
    qint64 pid = 0;
    int windowId = -1; ///< -1 until it shows something.
    /// Edge or corner (0, 0: the whole window) the program asked to drag.
    std::optional<std::pair<int, int>> drag;
    /// What it was last told.
    QSize size;
    QList<QWaylandXdgToplevel::State> states;
    QElapsedTimer sizeSent;

signals:
    void gone();
    void geometryChanged();
    void popupsChanged();

private:
    void place(ClientPopup &popup) const;

    QPointer<QWaylandSurface> m_surface;
    QRect m_geometry;
    std::vector<std::unique_ptr<ClientPopup>> m_popups;
};

/// Shows a surface and hands input to it. When the program starts a drag of
/// its own title bar or edge, the pointer moves the window instead.
class ClientItem : public QWaylandQuickItem {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(nexit::Client *client MEMBER m_client WRITE setClient NOTIFY clientChanged REQUIRED)

public:
    explicit ClientItem(QQuickItem *parent = nullptr);
    void setClient(Client *client);

signals:
    void clientChanged();

protected:
    void mousePressEvent(QMouseEvent *event) override;
    void mouseMoveEvent(QMouseEvent *event) override;
    void mouseReleaseEvent(QMouseEvent *event) override;
    void surfaceChangedEvent(QWaylandSurface *now, QWaylandSurface *before) override;

private:
    void showCursor(QWaylandSurface *cursor, int x, int y, QWaylandClient *of);
    void takeCursor();

    QPointer<Client> m_client;
    bool m_dragging = false;
    QPointF m_from, m_last;
    QRectF m_start;
    QWaylandView m_cursor; ///< To get at the picture of the cursor.
    QPoint m_hotspot;
};

} // namespace nexit
