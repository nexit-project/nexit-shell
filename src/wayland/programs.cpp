#include "programs.h"

#include <algorithm>
#include <utility>

namespace nexit {

// MARK: menus

/// No program has that many; one that is broken must not fill the memory.
bool MenuLink::full()
{
    return ++m_count > 2000;
}

void MenuLink::nexit_menu_v1_item(Resource *, const QString &id, const QString &label, const QString &keys, uint32_t state)
{
    if (!full()) m_open.back().items.emplace_back(MenuAction{id, label, keys, bool(state & state_enabled), bool(state & state_checked)});
}

void MenuLink::nexit_menu_v1_divider(Resource *)
{
    if (!full()) m_open.back().items.emplace_back(MenuDivider{});
}

void MenuLink::nexit_menu_v1_begin(Resource *, const QString &id, const QString &label, uint32_t state)
{
    if (full() || m_open.size() > 8) return;
    m_open.push_back(MenuSub{id, label, {}, bool(state & state_enabled)});
}

void MenuLink::nexit_menu_v1_end(Resource *)
{
    if (m_open.size() < 2) return;
    auto done = std::move(m_open.back());
    m_open.pop_back();
    m_open.back().items.emplace_back(std::move(done));
}

std::vector<MenuEntry> MenuLink::entries() const
{
    return m_open.front().items;
}

// MARK: one program

ProgramLink::ProgramLink(Programs *all, wl_client *client, uint32_t id, int version, const QString &name)
    : nexit_program_v1(client, id, version), name(name), m_all(all)
{
    all->m_programs.push_back(this);
}

void ProgramLink::nexit_program_v1_destroy_resource(Resource *)
{
    if (m_all) {
        m_all->m_programs.remove(this);
        emit m_all->gone(name);
    }
    delete this;
}

void ProgramLink::nexit_program_v1_set_menus(Resource *, wl_resource *list, uint32_t hasSettings)
{
    std::vector<MenuBarMenu> out;
    for (const auto &e : MenuLink::of(list)->entries())
        if (const auto *m = std::get_if<MenuSub>(&e)) out.push_back({m->label, m->items});
    menus = std::move(out);
    settings = hasSettings;
    if (m_all) emit m_all->changed();
}

void ProgramLink::nexit_program_v1_remember(Resource *, const QString &state)
{
    if (m_all && state.size() <= 4000) emit m_all->remembered(name, state);
}

void ProgramLink::nexit_program_v1_show_settings(Resource *, const QString &part)
{
    if (m_all) emit m_all->settingsWanted(part);
}

void ProgramLink::nexit_program_v1_set_trash(Resource *, uint32_t full)
{
    if (m_all) emit m_all->trashChanged(this, full);
}

void ProgramLink::nexit_program_v1_chosen(Resource *, uint32_t number, const QString &path)
{
    if (m_all) emit m_all->chosen(this, number, path);
}

// MARK: one window

WindowLink::WindowLink(Programs *all, wl_client *client, uint32_t id, int version, QWaylandSurface *surface)
    : nexit_window_v1(client, id, version), surface(surface), m_all(all)
{
    all->m_windows.push_back(this);
}

void WindowLink::nexit_window_v1_destroy_resource(Resource *)
{
    if (m_all) m_all->m_windows.remove(this);
    deleteLater();
}

void WindowLink::nexit_window_v1_set_buttons(Resource *, int32_t x, int32_t y)
{
    buttons = QPoint(x, y);
    emit changed();
}

void WindowLink::nexit_window_v1_set_desktop(Resource *)
{
    desktop = true;
}

void WindowLink::nexit_window_v1_set_extent(Resource *, int32_t x, int32_t y, int32_t width, int32_t height)
{
    extent = {x, y, width, height};
    emit changed();
}

void WindowLink::nexit_window_v1_raise(Resource *)
{
    if (m_all && surface) emit m_all->raiseWanted(surface);
}

void WindowLink::nexit_window_v1_open_menu(Resource *, wl_resource *menu, int32_t x, int32_t y)
{
    emit menuWanted(toVariant(MenuLink::of(menu)->entries()), {x, y});
}

// MARK: all of them

Programs::Programs(QWaylandCompositor *compositor) : nexit_desktop_v1(compositor->display(), 1) {}

Programs::~Programs() = default;

void Programs::setLook(bool dark, bool reduceTransparency)
{
    m_dark = dark;
    m_reduceTransparency = reduceTransparency;
    for (auto *r : resourceMap()) send_look(r->handle, dark, reduceTransparency);
}

ProgramLink *Programs::program(const QString &name) const
{
    const auto it = std::ranges::find(m_programs, name, &ProgramLink::name);
    return it == m_programs.end() ? nullptr : *it;
}

WindowLink *Programs::window(const QWaylandSurface *surface) const
{
    const auto it = std::ranges::find_if(m_windows, [&](const WindowLink *w) { return w->surface == surface; });
    return !surface || it == m_windows.end() ? nullptr : *it;
}

void Programs::nexit_desktop_v1_bind_resource(Resource *resource)
{
    send_look(resource->handle, m_dark, m_reduceTransparency);
}

void Programs::nexit_desktop_v1_get_program(Resource *resource, uint32_t id, const QString &name)
{
    auto *program = new ProgramLink(this, resource->client(), id, resource->version(), name);
    emit came(program);
    emit changed();
}

void Programs::nexit_desktop_v1_get_window(Resource *resource, uint32_t id, wl_resource *surface)
{
    new WindowLink(this, resource->client(), id, resource->version(), QWaylandSurface::fromResource(surface));
}

void Programs::nexit_desktop_v1_create_menu(Resource *resource, uint32_t id)
{
    new MenuLink(resource->client(), id, resource->version());
}

} // namespace nexit
