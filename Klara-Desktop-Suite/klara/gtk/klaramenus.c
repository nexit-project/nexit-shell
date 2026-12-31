// Puts the menu bars of GTK 3 programs into the Pane. GTK does so by itself
// only for the few that describe their menus with GMenu; this serves every
// GtkMenuBar. Loaded through GTK_PATH and GTK_MODULES (style/klara-style.sh).
//
// The bar stays in its window with no height: hidden, GTK would ignore the
// shortcuts in its menus.

#include <gdk/gdkwayland.h>
#include <gtk/gtk.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif
#include <libdbusmenu-glib/server.h>
#include <libdbusmenu-gtk/parser.h>

#include "appmenu-client-protocol.h"

typedef struct {
	GtkWidget *bar;
	DbusmenuServer *server;
	char *path;
	struct org_kde_kwin_appmenu *link; // Wayland
	struct wl_surface *surface;        // that it is for
	guint32 xid;                       // X11
	guint idle;
} Bar;

static GDBusConnection *bus;
static struct org_kde_kwin_appmenu_manager *manager;
static gboolean registrar; // on X11: somebody shows menus
static GQuark bar_quark;

static struct {
	void (*height)(GtkWidget *, gint *, gint *);
	void (*height_for_width)(GtkWidget *, gint, gint *, gint *);
	gboolean (*draw)(GtkWidget *, cairo_t *);
} gtk;

static Bar *bar_of(GtkWidget *w) { return g_object_get_qdata(G_OBJECT(w), bar_quark); }

// ── where the menus are ───────────────────────────────────────────────────

static void tell_registrar(const char *method, GVariant *args) {
	g_dbus_connection_call(bus, "com.canonical.AppMenu.Registrar", "/com/canonical/AppMenu/Registrar",
		"com.canonical.AppMenu.Registrar", method, args, NULL, G_DBUS_CALL_FLAGS_NO_AUTO_START, -1, NULL, NULL, NULL);
}

static void unlink_bar(Bar *b) {
	if (b->link) org_kde_kwin_appmenu_release(b->link);
	if (b->xid) tell_registrar("UnregisterWindow", g_variant_new("(u)", b->xid));
	b->link = NULL;
	b->surface = NULL;
	b->xid = 0;
}

static gboolean link_bar(gpointer data) {
	Bar *b = data;
	b->idle = 0;
	GdkWindow *window = gtk_widget_get_window(gtk_widget_get_toplevel(b->bar));
	if (!window) return G_SOURCE_REMOVE;
	if (GDK_IS_WAYLAND_WINDOW(window)) {
		// GTK makes a new surface each time the window is shown.
		struct wl_surface *s = gdk_wayland_window_get_wl_surface(window);
		if (!s || (s == b->surface && b->link)) return G_SOURCE_REMOVE;
		unlink_bar(b);
		b->surface = s;
		b->link = org_kde_kwin_appmenu_manager_create(manager, s);
		org_kde_kwin_appmenu_set_address(b->link, g_dbus_connection_get_unique_name(bus), b->path);
	}
#ifdef GDK_WINDOWING_X11
	else if (GDK_IS_X11_WINDOW(window)) {
		const guint32 xid = (guint32)gdk_x11_window_get_xid(window);
		if (xid == b->xid) return G_SOURCE_REMOVE;
		unlink_bar(b);
		b->xid = xid;
		tell_registrar("RegisterWindow", g_variant_new("(uo)", xid, b->path));
	}
#endif
	return G_SOURCE_REMOVE;
}

static void free_bar(gpointer data) {
	Bar *b = data;
	if (b->idle) g_source_remove(b->idle);
	unlink_bar(b);
	g_object_unref(b->server);
	g_free(b->path);
	g_free(b);
}

static void free_weak(gpointer data) {
	g_weak_ref_clear(data);
	g_free(data);
}

static gboolean on_map(GSignalInvocationHint *hint, guint n, const GValue *args, gpointer data) {
	GtkWidget *w = g_value_get_object(args);
	if (!GTK_IS_MENU_BAR(w) || !(manager || registrar)) return TRUE;
	GtkWidget *top = gtk_widget_get_toplevel(w);
	// Not of a menu or tooltip.
	if (!GTK_IS_WINDOW(top) || gtk_window_get_window_type(GTK_WINDOW(top)) != GTK_WINDOW_TOPLEVEL) return TRUE;
	Bar *b = bar_of(w);
	if (!b) {
		// A second bar of the window stays in it.
		GWeakRef *held = g_object_get_qdata(G_OBJECT(top), bar_quark);
		if (!held) {
			held = g_new0(GWeakRef, 1);
			g_weak_ref_init(held, NULL);
			g_object_set_qdata_full(G_OBJECT(top), bar_quark, held, free_weak);
		}
		GtkWidget *first = g_weak_ref_get(held);
		if (first) {
			g_object_unref(first);
			if (first != w) return TRUE;
		}
		g_weak_ref_set(held, w);
		static guint count;
		b = g_new0(Bar, 1);
		b->bar = w;
		b->path = g_strdup_printf("/org/klara/menus/%u", ++count);
		b->server = dbusmenu_server_new(b->path);
		DbusmenuMenuitem *root = dbusmenu_gtk_parse_menu_structure(w);
		dbusmenu_server_set_root(b->server, root);
		g_object_unref(root);
		g_object_set_qdata_full(G_OBJECT(w), bar_quark, b, free_bar);
		gtk_widget_queue_resize(w);
	}
	if (!b->idle) b->idle = g_idle_add(link_bar, b); // the window is shown after what is in it
	return TRUE;
}

// ── no room for it in the window ──────────────────────────────────────────

static void height(GtkWidget *w, gint *min, gint *natural) {
	if (bar_of(w)) *min = *natural = 0;
	else gtk.height(w, min, natural);
}

static void height_for_width(GtkWidget *w, gint width, gint *min, gint *natural) {
	if (bar_of(w)) *min = *natural = 0;
	else gtk.height_for_width(w, width, min, natural);
}

static gboolean draw(GtkWidget *w, cairo_t *cr) { return bar_of(w) ? FALSE : gtk.draw(w, cr); }

// ── start ─────────────────────────────────────────────────────────────────

static void on_global(void *data, struct wl_registry *registry, uint32_t name, const char *interface, uint32_t version) {
	if (g_str_equal(interface, org_kde_kwin_appmenu_manager_interface.name))
		manager = wl_registry_bind(registry, name, &org_kde_kwin_appmenu_manager_interface, 1);
}
static void on_global_remove(void *data, struct wl_registry *registry, uint32_t name) {}
static const struct wl_registry_listener registry_listener = {on_global, on_global_remove};

static void find_manager(struct wl_display *display) {
	// A queue of our own: GDK is not to be disturbed while it starts.
	struct wl_event_queue *queue = wl_display_create_queue(display);
	struct wl_display *wrapped = wl_proxy_create_wrapper(display);
	wl_proxy_set_queue((struct wl_proxy *)wrapped, queue);
	struct wl_registry *registry = wl_display_get_registry(wrapped);
	wl_proxy_wrapper_destroy(wrapped);
	wl_registry_add_listener(registry, &registry_listener, NULL);
	wl_display_roundtrip_queue(display, queue);
	wl_registry_destroy(registry);
	// It has no events, but must outlive the queue.
	if (manager) wl_proxy_set_queue((struct wl_proxy *)manager, NULL);
	wl_event_queue_destroy(queue);
}

G_MODULE_EXPORT void gtk_module_init(gint *argc, gchar ***argv) {
	GdkDisplay *display = gdk_display_get_default();
	if (!display || !(bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, NULL))) return;
	if (GDK_IS_WAYLAND_DISPLAY(display)) {
		find_manager(gdk_wayland_display_get_wl_display(display));
	} else {
		GVariant *r = g_dbus_connection_call_sync(bus, "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
			"NameHasOwner", g_variant_new("(s)", "com.canonical.AppMenu.Registrar"), G_VARIANT_TYPE("(b)"),
			G_DBUS_CALL_FLAGS_NONE, 1000, NULL, NULL);
		if (r) {
			g_variant_get(r, "(b)", &registrar);
			g_variant_unref(r);
		}
	}
	if (!manager && !registrar) return;

	bar_quark = g_quark_from_static_string("klara-menus");
	GtkWidgetClass *c = g_type_class_ref(GTK_TYPE_MENU_BAR);
	gtk.height = c->get_preferred_height;
	gtk.height_for_width = c->get_preferred_height_for_width;
	gtk.draw = c->draw;
	c->get_preferred_height = height;
	c->get_preferred_height_for_width = height_for_width;
	c->draw = draw;
	g_signal_add_emission_hook(g_signal_lookup("map", GTK_TYPE_WIDGET), 0, on_map, NULL, NULL);
}

// The module stays loaded: classes point into it.
G_MODULE_EXPORT const gchar *g_module_check_init(GModule *module) {
	g_module_make_resident(module);
	return NULL;
}
