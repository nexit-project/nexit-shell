// Programs that hold the pointer: games lock it in place and only want to know
// how far the mouse went, others keep it inside a part of their window.
//
// Only the window that has both the pointer and the keyboard may. So whatever
// takes the keyboard (the window switcher, Overview, the lock screen) frees it.
#pragma once

#include <cstdint>

#include "wayland.h"

namespace klara {

struct Server;

class PointerLock {
 public:
	explicit PointerLock(Server &server);

	// The pointer is over (sx, sy) of the client's surface that has it.
	void over(double sx, double sy);
	// The mouse moved: tells the client, and shortens the way to what is
	// allowed. False: the pointer stays where it is.
	bool move(uint32_t time, double &dx, double &dy, double raw_dx, double raw_dy);
	bool active() const { return active_; }

 private:
	void update();
	void release(bool tell);
	wlr_pointer_constraint_v1 *wanted() const;

	Server &server_;
	wlr_pointer_constraints_v1 *constraints_;
	wlr_relative_pointer_manager_v1 *relative_;
	wlr_pointer_constraint_v1 *active_ = nullptr;
	double x_ = 0, y_ = 0; // origin of the surface
	Listener new_, pointer_focus_, keyboard_focus_, destroy_;
};

} // namespace klara
