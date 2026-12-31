// Where programs keep their menu bar, so that Sora can show it in the Pane.
// The menu itself stays on the session D-Bus; a Wayland client only says for
// which surface it is:
//   gtk_shell1            GTK programs and LibreOffice (org.gtk.Menus)
//   org_kde_kwin_appmenu  KDE programs, Firefox (com.canonical.dbusmenu)
// Programs that know neither tell the registrar on the D-Bus, which is Sora's.
#pragma once

#include <memory>
#include <string>
#include <vector>

#include "wayland.h"

namespace klara {

struct Server;

class Menus {
 public:
	explicit Menus(Server &server);
	~Menus();
	Menus(const Menus &) = delete;
	Menus &operator=(const Menus &) = delete;

	// As JSON, "" if it has none:
	//   {bus, menubar, window, app}  org.gtk.Menus and the actions they name
	//   {bus, path}                  com.canonical.dbusmenu
	std::string describe(const wlr_surface *surface) const;

 private:
	struct Source;
	struct Requests;

	void add(wl_client *client, const wl_interface *interface, int version, uint32_t id, wl_resource *surface, const void *requests);
	void changed(const Source &source) const;

	Server &server_;
	std::vector<std::unique_ptr<Source>> sources_;
	wl_global *gtk_, *kde_;
};

} // namespace klara
