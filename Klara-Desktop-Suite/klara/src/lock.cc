#include "lock.h"

#include "content.h"
#include "input.h"
#include "outputs.h"
#include "server.h"

namespace klara {

class SessionLock::Surface {
 public:
	Surface(SessionLock &lock, wlr_session_lock_surface_v1 *wlr)
		: wlr(wlr), tree(wlr_scene_subsurface_tree_create(lock.server_.lock_tree, wlr->surface)), lock_(lock) {
		map_.connect<&Surface::on_map>(wlr->surface->events.map, this);
		destroy_.connect<&Surface::on_destroy>(wlr->events.destroy, this);
	}

	wlr_session_lock_surface_v1 *const wlr;
	wlr_scene_tree *const tree; // goes away with the surface

 private:
	void on_map() {
		lock_.server_.input->update_focus();
		lock_.server_.input->refresh_pointer();
	}

	void on_destroy() {
		Server &server = lock_.server_;
		erase_owned(lock_.surfaces_, this);
		server.input->update_focus();
	}

	SessionLock &lock_;
	Listener map_, destroy_;
};

SessionLock::SessionLock(Server &server)
	: server_(server), confirm_(server.loop, [this] { confirm(); }) { // a screen is off or slow: do not let the locker wait
	const float black[4] = {0, 0, 0, 1};
	wlr_scene_rect_create(server.lock_tree, 16384, 16384, black);
	new_lock_.connect<&SessionLock::on_new_lock>(wlr_session_lock_manager_v1_create(server.display)->events.new_lock, this);
}

SessionLock::~SessionLock() = default;

void SessionLock::on_new_lock(wlr_session_lock_v1 *lock) {
	if (active_) { // one locker at a time
		wlr_session_lock_v1_destroy(lock);
		return;
	}
	active_ = lock;
	new_surface_.connect<&SessionLock::on_new_surface>(lock->events.new_surface, this);
	unlock_.connect<&SessionLock::on_unlock>(lock->events.unlock, this);
	destroy_.connect<&SessionLock::on_destroy>(lock->events.destroy, this);
	set_locked(true);
	// "locked" may be sent only once no unlocked frame is on screen.
	unlocked_.clear();
	for (wlr_output *o : server_.outputs->all()) {
		if (!o->enabled) continue;
		unlocked_.push_back(o);
		wlr_output_schedule_frame(o);
	}
	confirm_.set(500);
	wlr_log(WLR_INFO, "klara: session locked by another program");
}

void SessionLock::frame_shown(const wlr_output *output) {
	if (std::erase(unlocked_, output) && unlocked_.empty()) confirm();
}

void SessionLock::confirm() {
	unlocked_.clear();
	confirm_.stop();
	if (active_) wlr_session_lock_v1_send_locked(active_);
}

void SessionLock::on_unlock() {
	release();
	set_locked(false);
	wlr_log(WLR_INFO, "klara: session unlocked");
}

void SessionLock::on_destroy() {
	release();
	wlr_log(WLR_ERROR, "klara: the locker went away without unlocking; staying locked");
}

void SessionLock::release() {
	unlocked_.clear();
	confirm_.stop();
	new_surface_.disconnect();
	unlock_.disconnect();
	destroy_.disconnect();
	active_ = nullptr;
}

void SessionLock::set_locked(bool on) {
	locked_ = on;
	server_.show_trees();
	if (on) server_.input->release_clients();
	else if (!server_.locked) server_.content->unlocked();
	server_.input->update_focus();
	server_.input->refresh_pointer();
}

void SessionLock::on_new_surface(wlr_session_lock_surface_v1 *w) {
	surfaces_.push_back(std::make_unique<Surface>(*this, w));
	place(*surfaces_.back());
}

void SessionLock::place(const Surface &s) const {
	const wlr_box box = server_.outputs->box(s.wlr->output), main = server_.outputs->box(server_.outputs->primary());
	// Mirrored screens show the same place; there only the primary's counts.
	const bool hidden = s.wlr->output != server_.outputs->primary() && box.x == main.x && box.y == main.y;
	wlr_scene_node_set_enabled(&s.tree->node, !hidden);
	wlr_scene_node_set_position(&s.tree->node, box.x, box.y);
	wlr_session_lock_surface_v1_configure(s.wlr, uint32_t(box.width), uint32_t(box.height));
}

wlr_surface *SessionLock::focus() const {
	wlr_surface *any = nullptr;
	for (const auto &s : surfaces_) {
		if (!s->wlr->surface->mapped) continue;
		if (s->wlr->output == server_.outputs->primary()) return s->wlr->surface;
		any = s->wlr->surface;
	}
	return any;
}

void SessionLock::resize() {
	for (const auto &s : surfaces_) place(*s);
}

} // namespace klara
