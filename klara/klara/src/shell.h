// Windows (xdg-shell ones, and those of X11 from xwayland.cc) and the
// "klara/shell" channel to Sora.
//
// Compositor → Sora (method calls):
//   map       {id, appId, title, width, height, pid, cgroup, parent, ownTitle,
//              minWidth, minHeight, maxWidth, maxHeight,   0 = none
//              xid, menu}               X11 window id; menu as in "menu"
//   menu      {id, menu}                   where the client keeps its menu bar
//              (menus.h); without `menu`: nowhere
//   frame     {id, ownTitle}               who draws the title bar changed
//   limits    {id, minWidth, minHeight, maxWidth, maxHeight}
//   unmap     {id}
//   title     {id, title, appId}
//   geometry  {id, width, height}          client committed a new size
//   activate  {id}                         user clicked into the client
//   requestMaximize / requestFullscreen {id, on}
//   requestMinimize {id}
//   requestMove {id} / requestResize {id, x, y}   the client's own title bar or
//              edge was dragged; x, y are -1, 0 or 1. From here on the pointer
//              is Sora's, button held, until it is released.
//   attention {id}                         wants focus, but without user input
//   reserved  {left, top, right, bottom}   taken by panels of other programs
//   idle      {}                           no input for the time Sora asked for
//   keyboardGroup {group}                  a key switched to another layout
//   devices   {mouse, touchpad, touch}     which of them there are
//   copied    {text}                       a program or Sora copied a text (not
//              one marked as secret, nor while locked). Pictures: clipboard.h
//   swipe     {x, y, fingers}              three or more moved that way: -1, 0, 1
//   screens   {width, height, scale, mirror, screens: [{name, monitor, builtIn,
//              on, primary, x, y, w, h, scale, transform, width, height, mhz,
//              modes: [[width, height, mhz], …]}]}
//              the box around all and its largest scale, then each screen:
//              x, y, w, h logical, width and height as the panel has them
// Sora → compositor:
//   hello                                  → as "screens"; re-sends map, devices
//   layout    {serial, windows: [{id, x, y, w, h, open: [x, y, w, h, …]}],
//              draw: [{id, slow, hold}]}
//              windows: content rects of the clients on screen, bottom→top.
//              Sora leaves a hole there or, if `open` is given, draws the
//              client itself; `open` are the boxes where it lies uncovered and
//              gets the pointer. draw: clients whose picture Sora needs, now
//              and on each change (see content.h). hold: Sora is about to take
//              over from the hole, the client should not draw on meanwhile
//   forget    {id}                         the last picture is not painted any more
//   configure {id, width, height}          ask the client for a new size
//   state     {id, maximized, fullscreen}
//   focus     {id | null}                  keyboard focus (null = Sora)
//   close     {id}
//   lock      {locked}                     hide clients, all input to Sora
//   idle      {seconds}                    when to send idle (0 = never)
//   keyboard  {layouts, variants, options, rate, delay} → {ok, group}
//   keyboardGroup {group}                  which of the layouts
//   workArea  {x, y, w, h, fullscreen}     area between Pane and Dock
//   configureScreens {mirror, screens: [{name, on, primary, x, y, scale,
//              transform, width, height, mhz}]} → bool; what is left out stays,
//              width 0 is what the screen likes best
//   pointer   {mouse: {speed, flat, natural, leftHanded}, touchpad: {the same,
//              tap, tapDrag, whileTyping, clickFingers}}
//   tint      {r, g, b}                    → bool; how much of each colour the
//              screens show, 0..1 (night light); false: none of them can
//   screenshot                             → bool, see screenshot.h
//   copyPicture {path}                     → bool; a PNG file to the clipboard
//   menuOpen  {open}                       a menu of the Pane is open: keys go to
//              Sora, but the client stays the active one
//   shortcut  {id, letter, shift}          Ctrl+letter for the client in focus
//   activationToken                        → token for a program Sora starts
//   quit                                   stop the compositor
#pragma once

#include <cstdint>
#include <functional>
#include <memory>
#include <string>
#include <string_view>
#include <vector>

#include "content.h"
#include "json.h"
#include "wayland.h"

namespace klara {

struct Server;
class Shell;

// A window of a client.
class Toplevel {
 public:
	struct Limits { // 0 = none
		int min_width = 0, min_height = 0, max_width = 0, max_height = 0;
		bool operator==(const Limits &) const = default;
	};

	Toplevel(Shell &shell, uint32_t id, wlr_surface *surface, wlr_scene_tree *tree);
	virtual ~Toplevel();
	Toplevel(const Toplevel &) = delete;
	Toplevel &operator=(const Toplevel &) = delete;

	// The window proper in surface coordinates, without a shadow around it.
	virtual wlr_box geometry() const = 0;
	virtual std::string app_id() const = 0;
	virtual std::string title() const = 0;
	virtual pid_t pid() const = 0;
	virtual bool draws_own_title() const = 0;
	virtual uint32_t parent_id() const = 0;
	virtual Limits limits() const = 0;
	virtual void set_size(int width, int height) = 0;
	virtual void set_activated(bool on) = 0;
	virtual void set_maximized(bool on) = 0;
	virtual void set_fullscreen(bool on) = 0;
	virtual void close() = 0;
	virtual void moved() {} // x and y are new
	virtual uint32_t x11_id() const { return 0; }

	// What the client did.
	void map();
	void unmap();
	void committed();
	void title_changed();
	void menu_changed();
	void update_frame(); // who draws the title bar may have changed
	void hand_over_move();
	void hand_over_resize(uint32_t edges);
	void ask(std::string_view method, bool on) const;
	void tell(std::string_view method) const;

	void send_map();
	bool drawn_at(double x, double y) const;

	Shell &shell;
	Server &server;
	const uint32_t id;
	wlr_surface *const surface;
	wlr_scene_tree *const tree;       // in clients_tree; goes away with the surface
	wlr_scene_tree *const popup_tree; // in popups_tree, follows tree
	bool mapped = false;
	bool placed = false;  // Sora reported a rect for it in the last layout
	int x = 0, y = 0;     // where Sora put it
	Picture picture;

 protected:
	int width_ = 0, height_ = 0; // last committed size
	bool own_title_ = false;     // it has no title bar from Sora

 private:
	friend class Shell;

	Limits limits_;
	uint32_t hide_at_ = 0; // no longer placed: hidden when this frame is shown
	// Sora draws the window itself, over ours. Pointer input in these boxes
	// (screen coordinates) is still the client's.
	std::vector<wlr_box> open_;
};

class Shell {
 public:
	explicit Shell(Server &server);
	~Shell();

	// A call from Sora. `reply` gets the result as JSON, sometimes later.
	void call(std::string_view method, const Json &args, std::function<void(std::string_view)> reply);

	Toplevel *by_id(uint32_t id) const;
	// The window a surface is part of, or null.
	Toplevel *of(wlr_surface *surface) const;
	// The client whose content Sora draws at this point, or null.
	Toplevel *drawn_at(double x, double y) const;
	const std::vector<std::unique_ptr<Toplevel>> &toplevels() const { return toplevels_; }

	void focus(uint32_t id);
	uint32_t focused() const { return focused_; } // 0 = Sora itself
	bool menu_open() const { return menu_open_; } // of Sora: it gets the keys
	void set_locked(bool locked);
	void frame_shown(); // a new frame of Sora is on screen

	Server &server() const { return server_; }
	uint32_t next_id() { return ++next_id_; }
	void add(std::unique_ptr<Toplevel> t) { toplevels_.push_back(std::move(t)); }
	void remove(const Toplevel *t);
	// A menu of a client, in the tree of what it belongs to.
	void add_popup(wlr_xdg_popup *popup, wlr_scene_tree *parent);
	// The surface that a subsurface or a menu (of a menu …) belongs to.
	static wlr_surface *root_of(wlr_surface *surface);

 private:
	friend class Toplevel;
	class XdgToplevel;
	class Popup;
	struct Ghost;

	void apply_layout(const Json &args);
	void leave_ghost(const Toplevel &t, wlr_buffer *picture);
	void on_new_xdg_surface(wlr_xdg_surface *xdg);
	void on_new_decoration(wlr_xdg_toplevel_decoration_v1 *decoration);

	Server &server_;
	std::vector<std::unique_ptr<Toplevel>> toplevels_; // oldest first
	std::vector<std::unique_ptr<Popup>> popups_;
	std::vector<std::unique_ptr<Ghost>> ghosts_; // last picture of closed windows
	uint32_t next_id_ = 0, focused_ = 0;
	bool menu_open_ = false;
	Listener new_xdg_surface_, new_decoration_;
};

} // namespace klara
