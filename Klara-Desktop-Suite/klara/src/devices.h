// Mice, touchpads and touchscreens: how they behave (libinput does the work)
// and what is done with more than one finger.
//
// Swipes with three or more fingers belong to Sora ("swipe" in shell.h);
// pinching, turning and holding go to the client under the pointer.
#pragma once

#include <memory>
#include <string>
#include <vector>

#include "json.h"
#include "wayland.h"

namespace klara {

struct Server;

// What Sora sets, and what applies until it does (the login screen).
struct PointerConfig {
	double speed = 0; // -1..1
	bool flat = false; // no acceleration
	bool natural = false; // the content follows the fingers
	bool left_handed = false;
	// Touchpads only:
	bool tap = true, tap_drag = true;
	bool while_typing = false; // stays on then
	bool click_fingers = true; // two fingers: right button; else the corner
};

class Devices {
 public:
	Devices(Server &server, wlr_cursor *cursor);
	~Devices();

	void add(wlr_input_device *device); // pointer or touchscreen
	void configure(const Json &args); // {mouse: {…}, touchpad: {…}}
	std::string present() const; // {mouse, touchpad, touch}: is there one?
	bool has_touch() const;
	void map_touch(); // to its screen, after a change of either

 private:
	class Device;

	void remove(const Device *device);
	void changed();
	bool client_has_pointer() const;

	void on_swipe_begin(wlr_pointer_swipe_begin_event *e);
	void on_swipe_update(wlr_pointer_swipe_update_event *e);
	void on_swipe_end(wlr_pointer_swipe_end_event *e);
	void on_pinch_begin(wlr_pointer_pinch_begin_event *e);
	void on_pinch_update(wlr_pointer_pinch_update_event *e);
	void on_pinch_end(wlr_pointer_pinch_end_event *e);
	void on_hold_begin(wlr_pointer_hold_begin_event *e);
	void on_hold_end(wlr_pointer_hold_end_event *e);

	Server &server_;
	wlr_cursor *const cursor_;
	wlr_pointer_gestures_v1 *const gestures_;
	std::vector<std::unique_ptr<Device>> devices_;
	PointerConfig mouse_, touchpad_ = {.natural = true};

	uint32_t fingers_ = 0; // of a swipe that is Sora's; 0: none
	double dx_ = 0, dy_ = 0;
	bool sent_ = false;
	Listener swipe_begin_, swipe_update_, swipe_end_, pinch_begin_, pinch_update_, pinch_end_, hold_begin_, hold_end_;
};

} // namespace klara
