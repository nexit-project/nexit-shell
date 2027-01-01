#pragma once

#include "core/menu.h"
#include "qwayland-server-nexit-desktop-v1.h"

#include <QObject>
#include <QPoint>
#include <QPointer>
#include <QWaylandCompositor>
#include <QWaylandSurface>

#include <list>
#include <optional>
#include <vector>

namespace nexit {

class ProgramLink;
class WindowLink;

/// Programs that were made for this desktop: they give it their menus and draw
/// their own title bars (protocols/nexit-desktop-v1.xml).
class Programs : public QObject, public QtWaylandServer::nexit_desktop_v1 {
    Q_OBJECT

public:
    explicit Programs(QWaylandCompositor *compositor);
    ~Programs() override;

    void setLook(bool dark, bool reduceTransparency);

    /// The program with this app id; null if none of that name is connected.
    [[nodiscard]] ProgramLink *program(const QString &name) const;
    /// What a program said about the window with this surface.
    [[nodiscard]] WindowLink *window(const QWaylandSurface *surface) const;

signals:
    void changed(); ///< A program came or went, or has other menus.
    void came(ProgramLink *program);
    void gone(const QString &name);
    void trashChanged(ProgramLink *program, bool full);
    void settingsWanted(const QString &part);
    void remembered(const QString &name, const QString &state);
    void chosen(ProgramLink *program, uint number, const QString &path);
    void raiseWanted(QWaylandSurface *surface);

protected:
    void nexit_desktop_v1_bind_resource(Resource *resource) override;
    void nexit_desktop_v1_destroy(Resource *resource) override { wl_resource_destroy(resource->handle); }
    void nexit_desktop_v1_get_program(Resource *resource, uint32_t id, const QString &name) override;
    void nexit_desktop_v1_get_window(Resource *resource, uint32_t id, wl_resource *surface) override;
    void nexit_desktop_v1_create_menu(Resource *resource, uint32_t id) override;

private:
    friend class ProgramLink;
    friend class WindowLink;
    std::list<ProgramLink *> m_programs;
    std::list<WindowLink *> m_windows;
    bool m_dark = false, m_reduceTransparency = false;
};

/// A list of entries on its way here.
class MenuLink : public QtWaylandServer::nexit_menu_v1 {
public:
    using nexit_menu_v1::nexit_menu_v1;
    [[nodiscard]] static MenuLink *of(wl_resource *resource) { return static_cast<MenuLink *>(Resource::fromResource(resource)->object()); }

    [[nodiscard]] std::vector<MenuEntry> entries() const;

protected:
    void nexit_menu_v1_destroy_resource(Resource *) override { delete this; }
    void nexit_menu_v1_destroy(Resource *resource) override { wl_resource_destroy(resource->handle); }
    void nexit_menu_v1_item(Resource *, const QString &id, const QString &label, const QString &keys, uint32_t state) override;
    void nexit_menu_v1_divider(Resource *) override;
    void nexit_menu_v1_begin(Resource *, const QString &id, const QString &label, uint32_t state) override;
    void nexit_menu_v1_end(Resource *) override;

private:
    [[nodiscard]] bool full();
    /// The menus that are open now, the innermost last; the first is the list.
    std::vector<MenuSub> m_open{1};
    int m_count = 0;
};

class ProgramLink : public QtWaylandServer::nexit_program_v1 {
public:
    ProgramLink(Programs *all, wl_client *client, uint32_t id, int version, const QString &name);

    const QString name;
    std::optional<std::vector<MenuBarMenu>> menus; ///< Once it has said so.
    bool settings = false;

protected:
    void nexit_program_v1_destroy_resource(Resource *) override;
    void nexit_program_v1_destroy(Resource *resource) override { wl_resource_destroy(resource->handle); }
    void nexit_program_v1_set_menus(Resource *, wl_resource *menus, uint32_t settings) override;
    void nexit_program_v1_remember(Resource *, const QString &state) override;
    void nexit_program_v1_show_settings(Resource *, const QString &part) override;
    void nexit_program_v1_set_trash(Resource *, uint32_t full) override;
    void nexit_program_v1_chosen(Resource *, uint32_t number, const QString &path) override;

private:
    QPointer<Programs> m_all;
};

class WindowLink : public QObject, public QtWaylandServer::nexit_window_v1 {
    Q_OBJECT

public:
    WindowLink(Programs *all, wl_client *client, uint32_t id, int version, QWaylandSurface *surface);

    const QPointer<QWaylandSurface> surface;
    std::optional<QPoint> buttons; ///< It draws its title bar itself.
    bool desktop = false;          ///< The icons on the wallpaper.
    QRect extent;                  ///< Where there is something to see.

signals:
    void changed();
    void menuWanted(const QVariantList &items, QPoint at);

protected:
    void nexit_window_v1_destroy_resource(Resource *) override;
    void nexit_window_v1_destroy(Resource *resource) override { wl_resource_destroy(resource->handle); }
    void nexit_window_v1_set_buttons(Resource *, int32_t x, int32_t y) override;
    void nexit_window_v1_set_desktop(Resource *) override;
    void nexit_window_v1_set_extent(Resource *, int32_t x, int32_t y, int32_t width, int32_t height) override;
    void nexit_window_v1_raise(Resource *) override;
    void nexit_window_v1_open_menu(Resource *, wl_resource *menu, int32_t x, int32_t y) override;

private:
    QPointer<Programs> m_all;
};

} // namespace nexit
