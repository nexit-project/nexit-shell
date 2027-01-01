#pragma once

#include "qwayland-server-server-decoration.h"
#include "qwayland-server-xdg-decoration-unstable-v1.h"

namespace nexit {

/// Every window has the title bar of the shell, whatever its program is
/// written with. So whoever asks, and whatever for, the answer is the same:
/// the server draws it. Qt and most others ask through xdg-decoration.
class XdgDecorations : public QtWaylandServer::zxdg_decoration_manager_v1 {
public:
    explicit XdgDecorations(wl_display *display) : zxdg_decoration_manager_v1(display, 1) {}

protected:
    void zxdg_decoration_manager_v1_destroy(Resource *resource) override;
    void zxdg_decoration_manager_v1_get_toplevel_decoration(Resource *resource, uint32_t id, wl_resource *toplevel) override;
};

/// GTK asks through the older protocol of KDE.
class KdeDecorations : public QtWaylandServer::org_kde_kwin_server_decoration_manager {
public:
    explicit KdeDecorations(wl_display *display) : org_kde_kwin_server_decoration_manager(display, 1) {}

protected:
    void org_kde_kwin_server_decoration_manager_bind_resource(Resource *resource) override;
    void org_kde_kwin_server_decoration_manager_create(Resource *resource, uint32_t id, wl_resource *surface) override;
};

} // namespace nexit
