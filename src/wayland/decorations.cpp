#include "decorations.h"

namespace nexit {

namespace {

class XdgDecoration : public QtWaylandServer::zxdg_toplevel_decoration_v1 {
public:
    XdgDecoration(wl_client *client, uint32_t id, int version) : zxdg_toplevel_decoration_v1(client, id, version) { send_configure(mode_server_side); }

protected:
    void zxdg_toplevel_decoration_v1_destroy_resource(Resource *) override { delete this; }
    void zxdg_toplevel_decoration_v1_destroy(Resource *resource) override { wl_resource_destroy(resource->handle); }
    void zxdg_toplevel_decoration_v1_set_mode(Resource *, uint32_t) override { send_configure(mode_server_side); }
    void zxdg_toplevel_decoration_v1_unset_mode(Resource *) override { send_configure(mode_server_side); }
};

class KdeDecoration : public QtWaylandServer::org_kde_kwin_server_decoration {
public:
    KdeDecoration(wl_client *client, uint32_t id, int version) : org_kde_kwin_server_decoration(client, id, version) { send_mode(mode_Server); }

protected:
    void org_kde_kwin_server_decoration_destroy_resource(Resource *) override { delete this; }
    void org_kde_kwin_server_decoration_release(Resource *resource) override { wl_resource_destroy(resource->handle); }
    void org_kde_kwin_server_decoration_request_mode(Resource *, uint32_t mode) override
    {
        // One without any frame is no window of ours to argue with: it gets
        // what it asks for, and the shell's title bar all the same.
        send_mode(mode == mode_None ? mode_None : mode_Server);
    }
};

} // namespace

void XdgDecorations::zxdg_decoration_manager_v1_destroy(Resource *resource)
{
    wl_resource_destroy(resource->handle);
}

void XdgDecorations::zxdg_decoration_manager_v1_get_toplevel_decoration(Resource *resource, uint32_t id, wl_resource *)
{
    new XdgDecoration(resource->client(), id, resource->version());
}

void KdeDecorations::org_kde_kwin_server_decoration_manager_bind_resource(Resource *resource)
{
    send_default_mode(resource->handle, mode_Server);
}

void KdeDecorations::org_kde_kwin_server_decoration_manager_create(Resource *resource, uint32_t id, wl_resource *)
{
    new KdeDecoration(resource->client(), id, resource->version());
}

} // namespace nexit
