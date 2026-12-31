#include "pointer_lock.h"

#include <cmath>

#include "input.h"
#include "server.h"
#include "shell.h"

namespace klara {

PointerLock::PointerLock(Server &server)
	: server_(server),
	  constraints_(wlr_pointer_constraints_v1_create(server.display)),
	  relative_(wlr_relative_pointer_manager_v1_create(server.display)) {
	new_.connect(constraints_->events.new_constraint, [this] { update(); });
	pointer_focus_.connect(server.seat->pointer_state.events.focus_change, [this] { update(); });
	keyboard_focus_.connect(server.seat->keyboard_state.events.focus_change, [this] { update(); });
}

void PointerLock::over(double sx, double sy) {
	const wlr_cursor *cursor = server_.input->cursor();
	x_ = cursor->x - sx;
	y_ = cursor->y - sy;
	update();
}

wlr_pointer_constraint_v1 *PointerLock::wanted() const {
	wlr_seat *seat = server_.seat;
	wlr_surface *surface = seat->pointer_state.focused_surface, *typing = seat->keyboard_state.focused_surface;
	if (!surface || !typing || seat->drag || server_.covered() || server_.shell->menu_open()) return nullptr;
	const Toplevel *t = server_.shell->of(surface);
	if (!t || t != server_.shell->of(typing)) return nullptr;
	return wlr_pointer_constraints_v1_constraint_for_surface(constraints_, surface, seat);
}

void PointerLock::update() {
	if (!server_.input || !server_.shell) return; // starting or stopping
	wlr_pointer_constraint_v1 *want = wanted();
	if (want == active_) return;
	if (active_) {
		release(true);
		want = wanted(); // that may have ended some
	}
	if (!want) return;
	const wlr_cursor *cursor = server_.input->cursor();
	const int sx = int(std::floor(cursor->x - x_)), sy = int(std::floor(cursor->y - y_));
	if (!pixman_region32_contains_point(&want->region, sx, sy, nullptr)) return; // once it gets there
	active_ = want;
	destroy_.connect(want->events.destroy, [this] { release(false); });
	wlr_pointer_constraint_v1_send_activated(want);
}

void PointerLock::release(bool tell) {
	wlr_pointer_constraint_v1 *was = std::exchange(active_, nullptr);
	destroy_.disconnect();
	// Where the program drew a pointer of its own meanwhile.
	if (was->type == WLR_POINTER_CONSTRAINT_V1_LOCKED && (was->current.committed & WLR_POINTER_CONSTRAINT_V1_STATE_CURSOR_HINT)) {
		wlr_cursor_warp_closest(server_.input->cursor(), nullptr, x_ + was->current.cursor_hint.x, y_ + was->current.cursor_hint.y);
		server_.input->refresh_pointer();
	}
	if (tell) wlr_pointer_constraint_v1_send_deactivated(was); // may destroy it
}

bool PointerLock::move(uint32_t time, double &dx, double &dy, double raw_dx, double raw_dy) {
	wlr_relative_pointer_manager_v1_send_relative_motion(relative_, server_.seat, uint64_t(time) * 1000, dx, dy, raw_dx, raw_dy);
	update();
	if (!active_) return true;
	if (active_->type == WLR_POINTER_CONSTRAINT_V1_LOCKED) return false;
	const wlr_cursor *cursor = server_.input->cursor();
	const double sx = cursor->x - x_, sy = cursor->y - y_;
	double to_x, to_y;
	if (wlr_region_confine(&active_->region, sx, sy, sx + dx, sy + dy, &to_x, &to_y)) {
		dx = to_x - sx;
		dy = to_y - sy;
	} else {
		release(true); // the part it may be in is elsewhere now
	}
	return true;
}

} // namespace klara
