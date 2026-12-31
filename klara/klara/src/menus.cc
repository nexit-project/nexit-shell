#include "menus.h"

#include <iterator>

#include "appmenu-protocol.h"
#include "gtk-shell-protocol.h"
#include "json.h"
#include "server.h"
#include "shell.h"

namespace klara {

// What one protocol object says about one surface.
struct Menus::Source {
	Menus &menus;
	wlr_surface *surface; // null once it is gone
	std::string address;  // JSON, "" = no menu
	Listener surface_gone;

	void set(std::string to) {
		if (std::exchange(address, std::move(to)) != address) menus.changed(*this);
	}
};

struct Menus::Requests {
	static Source *of(wl_resource *resource) { return static_cast<Source *>(wl_resource_get_user_data(resource)); }
	static void destroy(wl_client *, wl_resource *resource) { wl_resource_destroy(resource); }
	static std::string_view text(const char *s) { return s ? s : ""; }

	// GTK has a menu bar on D-Bus only if we say that it is shown elsewhere;
	// then it leaves its own out.
	static void bind_gtk(wl_client *client, void *self, uint32_t version, uint32_t id) {
		static const struct gtk_shell1_interface requests = {
			.get_gtk_surface = [](wl_client *c, wl_resource *shell, uint32_t id, wl_resource *surface) {
				static_cast<Menus *>(wl_resource_get_user_data(shell))
					->add(c, &gtk_surface1_interface, wl_resource_get_version(shell), id, surface, &gtk_surface_requests);
			},
			// xdg-activation does these.
			.set_startup_id = [](wl_client *, wl_resource *, const char *) {},
			.system_bell = [](wl_client *, wl_resource *, wl_resource *) {},
			.notify_launch = [](wl_client *, wl_resource *, const char *) {},
		};
		wl_resource *shell = wl_resource_create(client, &gtk_shell1_interface, int(version), id);
		if (!shell) return wl_client_post_no_memory(client);
		wl_resource_set_implementation(shell, &requests, self, nullptr);
		gtk_shell1_send_capabilities(shell, GTK_SHELL1_CAPABILITY_GLOBAL_MENU_BAR);
	}

	static constexpr struct gtk_surface1_interface gtk_surface_requests = {
		.set_dbus_properties = [](wl_client *, wl_resource *r, const char *, const char *, const char *menubar, const char *window,
				const char *app, const char *bus) {
			const bool any = !text(menubar).empty() && !text(bus).empty();
			if (Source *s = of(r)) s->set(!any ? "" : JsonObject().add("bus", bus).add("menubar", menubar).add("window", window).add("app", app).text());
		},
		.set_modal = [](wl_client *, wl_resource *) {},
		.unset_modal = [](wl_client *, wl_resource *) {},
		.present = [](wl_client *, wl_resource *, uint32_t) {},
		.request_focus = [](wl_client *, wl_resource *, const char *) {},
		.release = destroy,
		.titlebar_gesture = [](wl_client *, wl_resource *, uint32_t, wl_resource *, uint32_t) {}, // not in our version
	};

	static void bind_kde(wl_client *client, void *self, uint32_t version, uint32_t id) {
		static const struct org_kde_kwin_appmenu_manager_interface requests = {
			.create = [](wl_client *c, wl_resource *manager, uint32_t id, wl_resource *surface) {
				static_cast<Menus *>(wl_resource_get_user_data(manager))
					->add(c, &org_kde_kwin_appmenu_interface, wl_resource_get_version(manager), id, surface, &kde_requests);
			},
			.release = destroy,
		};
		wl_resource *manager = wl_resource_create(client, &org_kde_kwin_appmenu_manager_interface, int(version), id);
		if (!manager) return wl_client_post_no_memory(client);
		wl_resource_set_implementation(manager, &requests, self, nullptr);
	}

	static constexpr struct org_kde_kwin_appmenu_interface kde_requests = {
		.set_address = [](wl_client *, wl_resource *r, const char *bus, const char *path) {
			const bool any = !text(bus).empty() && !text(path).empty();
			if (Source *s = of(r)) s->set(any ? JsonObject().add("bus", bus).add("path", path).text() : "");
		},
		.release = destroy,
	};
};

Menus::Menus(Server &server)
	: server_(server),
	  // Not 5: from there on GTK leaves double clicks on its title bar to us.
	  gtk_(wl_global_create(server.display, &gtk_shell1_interface, 4, this, Requests::bind_gtk)),
	  kde_(wl_global_create(server.display, &org_kde_kwin_appmenu_manager_interface, 2, this, Requests::bind_kde)) {}

// The clients are gone by now, and their objects with them.
Menus::~Menus() {
	wl_global_destroy(gtk_);
	wl_global_destroy(kde_);
}

void Menus::add(wl_client *client, const wl_interface *interface, int version, uint32_t id, wl_resource *surface, const void *requests) {
	wl_resource *resource = wl_resource_create(client, interface, version, id);
	if (!resource) return wl_client_post_no_memory(client);
	auto &s = sources_.emplace_back(new Source{.menus = *this, .surface = wlr_surface_from_resource(surface), .address = {}, .surface_gone = {}});
	s->surface_gone.connect(s->surface->events.destroy, [s = s.get()] {
		s->surface = nullptr;
		s->surface_gone.disconnect();
	});
	wl_resource_set_implementation(resource, requests, s.get(), [](wl_resource *r) {
		Source *s = Requests::of(r);
		s->set("");
		erase_owned(s->menus.sources_, s);
	});
	if (interface == &gtk_surface1_interface && version >= GTK_SURFACE1_CONFIGURE_EDGES_SINCE_VERSION) {
		uint32_t all[] = {GTK_SURFACE1_EDGE_CONSTRAINT_RESIZABLE_TOP, GTK_SURFACE1_EDGE_CONSTRAINT_RESIZABLE_RIGHT,
			GTK_SURFACE1_EDGE_CONSTRAINT_RESIZABLE_BOTTOM, GTK_SURFACE1_EDGE_CONSTRAINT_RESIZABLE_LEFT};
		wl_array edges = {.size = sizeof all, .alloc = 0, .data = all};
		gtk_surface1_send_configure_edges(resource, &edges);
	}
}

void Menus::changed(const Source &source) const {
	if (!source.surface) return;
	for (const auto &t : server_.shell->toplevels()) {
		if (t->surface == source.surface) t->menu_changed();
	}
}

std::string Menus::describe(const wlr_surface *surface) const {
	for (auto s = sources_.rbegin(); s != sources_.rend(); ++s) {
		if ((*s)->surface == surface && !(*s)->address.empty()) return (*s)->address;
	}
	return {};
}

} // namespace klara
