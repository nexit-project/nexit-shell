#include "devices.h"

#include <algorithm>
#include <cmath>
#include <string_view>

#include "flutter.h"
#include "input.h"
#include "outputs.h"
#include "server.h"

namespace klara {

namespace {

constexpr double SWIPE = 60; // px of a touchpad until a swipe counts

void apply(libinput_device *d, const PointerConfig &c, bool touchpad) {
	// What a device does not have says so and stays as it is.
	if (libinput_device_config_accel_is_available(d)) {
		libinput_device_config_accel_set_profile(d, c.flat ? LIBINPUT_CONFIG_ACCEL_PROFILE_FLAT : LIBINPUT_CONFIG_ACCEL_PROFILE_ADAPTIVE);
		libinput_device_config_accel_set_speed(d, std::clamp(c.speed, -1.0, 1.0));
	}
	if (libinput_device_config_scroll_has_natural_scroll(d)) libinput_device_config_scroll_set_natural_scroll_enabled(d, c.natural);
	if (libinput_device_config_left_handed_is_available(d)) libinput_device_config_left_handed_set(d, c.left_handed);
	if (!touchpad) return;
	libinput_device_config_tap_set_enabled(d, c.tap ? LIBINPUT_CONFIG_TAP_ENABLED : LIBINPUT_CONFIG_TAP_DISABLED);
	libinput_device_config_tap_set_drag_enabled(d, c.tap_drag ? LIBINPUT_CONFIG_DRAG_ENABLED : LIBINPUT_CONFIG_DRAG_DISABLED);
	if (libinput_device_config_dwt_is_available(d)) {
		libinput_device_config_dwt_set_enabled(d, c.while_typing ? LIBINPUT_CONFIG_DWT_DISABLED : LIBINPUT_CONFIG_DWT_ENABLED);
	}
	const auto click = c.click_fingers ? LIBINPUT_CONFIG_CLICK_METHOD_CLICKFINGER : LIBINPUT_CONFIG_CLICK_METHOD_BUTTON_AREAS;
	if (libinput_device_config_click_get_methods(d) & click) libinput_device_config_click_set_method(d, click);
	if (libinput_device_config_scroll_get_methods(d) & LIBINPUT_CONFIG_SCROLL_2FG) {
		libinput_device_config_scroll_set_method(d, LIBINPUT_CONFIG_SCROLL_2FG);
	}
}

PointerConfig read(const Json &j, const PointerConfig &before) {
	const auto flag = [&](const char *key, bool now) { return j[key].boolean().value_or(now); };
	return {
		.speed = j["speed"].number(before.speed),
		.flat = flag("flat", before.flat),
		.natural = flag("natural", before.natural),
		.left_handed = flag("leftHanded", before.left_handed),
		.tap = flag("tap", before.tap),
		.tap_drag = flag("tapDrag", before.tap_drag),
		.while_typing = flag("whileTyping", before.while_typing),
		.click_fingers = flag("clickFingers", before.click_fingers),
	};
}

} // namespace

class Devices::Device {
 public:
	enum class Kind { Mouse, Touchpad, Touch };

	Device(Devices &all, wlr_input_device *wlr)
		: wlr(wlr), libinput(wlr_input_device_is_libinput(wlr) ? wlr_libinput_get_device_handle(wlr) : nullptr),
		  kind(wlr->type == WLR_INPUT_DEVICE_TOUCH ? Kind::Touch
			  : libinput && libinput_device_config_tap_get_finger_count(libinput) > 0 ? Kind::Touchpad : Kind::Mouse),
		  all_(all) {
		destroy_.connect<&Device::on_destroy>(wlr->events.destroy, this);
	}

	void configure() const {
		if (libinput && kind != Kind::Touch) apply(libinput, kind == Kind::Touchpad ? all_.touchpad_ : all_.mouse_, kind == Kind::Touchpad);
	}

	wlr_input_device *const wlr;
	libinput_device *const libinput; // null when nested
	const Kind kind;

 private:
	void on_destroy() { all_.remove(this); }

	Devices &all_;
	Listener destroy_;
};

Devices::Devices(Server &server, wlr_cursor *cursor)
	: server_(server), cursor_(cursor), gestures_(wlr_pointer_gestures_v1_create(server.display)) {
	auto &e = cursor->events;
	swipe_begin_.connect<&Devices::on_swipe_begin>(e.swipe_begin, this);
	swipe_update_.connect<&Devices::on_swipe_update>(e.swipe_update, this);
	swipe_end_.connect<&Devices::on_swipe_end>(e.swipe_end, this);
	pinch_begin_.connect<&Devices::on_pinch_begin>(e.pinch_begin, this);
	pinch_update_.connect<&Devices::on_pinch_update>(e.pinch_update, this);
	pinch_end_.connect<&Devices::on_pinch_end>(e.pinch_end, this);
	hold_begin_.connect<&Devices::on_hold_begin>(e.hold_begin, this);
	hold_end_.connect<&Devices::on_hold_end>(e.hold_end, this);
}

Devices::~Devices() = default;

void Devices::add(wlr_input_device *device) {
	wlr_cursor_attach_input_device(cursor_, device);
	devices_.push_back(std::make_unique<Device>(*this, device));
	const Device &d = *devices_.back();
	d.configure();
	static constexpr const char *names[] = {"mouse", "touchpad", "touchscreen"};
	wlr_log(WLR_INFO, "klara: %s '%s'", names[int(d.kind)], device->name ? device->name : "");
	changed();
}

void Devices::remove(const Device *device) {
	erase_owned(devices_, device);
	changed();
}

void Devices::changed() {
	map_touch();
	server_.flutter->invoke("devices", present());
}

void Devices::configure(const Json &args) {
	mouse_ = read(args["mouse"], mouse_);
	touchpad_ = read(args["touchpad"], touchpad_);
	for (const auto &d : devices_) d->configure();
}

bool Devices::has_touch() const {
	return std::ranges::any_of(devices_, [](const auto &d) { return d->kind == Device::Kind::Touch; });
}

std::string Devices::present() const {
	const auto any = [&](Device::Kind kind) { return std::ranges::any_of(devices_, [&](const auto &d) { return d->kind == kind; }); };
	return JsonObject().add("mouse", any(Device::Kind::Mouse)).add("touchpad", any(Device::Kind::Touchpad)).add("touch", any(Device::Kind::Touch)).text();
}

void Devices::map_touch() {
	if (!server_.outputs) return; // starting
	for (const auto &d : devices_) {
		if (d->kind != Device::Kind::Touch) continue;
		// udev may know the screen; else it is the one built in, if any.
		const char *name = wlr_touch_from_input_device(d->wlr)->output_name;
		wlr_cursor_map_input_to_output(cursor_, d->wlr, server_.outputs->for_touch(name ? name : ""));
	}
}

// ── gestures ──────────────────────────────────────────────────────────────

bool Devices::client_has_pointer() const {
	return !server_.covered() && server_.seat->pointer_state.focused_surface;
}

void Devices::on_swipe_begin(wlr_pointer_swipe_begin_event *e) {
	server_.input->activity();
	fingers_ = server_.covered() ? 0 : e->fingers;
	dx_ = dy_ = 0;
	sent_ = false;
}

void Devices::on_swipe_update(wlr_pointer_swipe_update_event *e) {
	if (!fingers_ || sent_) return;
	dx_ += e->dx;
	dy_ += e->dy;
	const bool sideways = std::abs(dx_) > std::abs(dy_);
	const double way = sideways ? dx_ : dy_;
	if (std::abs(way) < SWIPE) return;
	// One swipe does one thing; the rest of the movement is left out.
	sent_ = true;
	const int sign = way < 0 ? -1 : 1;
	server_.flutter->invoke("swipe", JsonObject().add("x", sideways ? sign : 0).add("y", sideways ? 0 : sign).add("fingers", fingers_).text());
}

void Devices::on_swipe_end(wlr_pointer_swipe_end_event *) { fingers_ = 0; }

void Devices::on_pinch_begin(wlr_pointer_pinch_begin_event *e) {
	server_.input->activity();
	if (client_has_pointer()) wlr_pointer_gestures_v1_send_pinch_begin(gestures_, server_.seat, e->time_msec, e->fingers);
}

void Devices::on_pinch_update(wlr_pointer_pinch_update_event *e) {
	if (client_has_pointer()) wlr_pointer_gestures_v1_send_pinch_update(gestures_, server_.seat, e->time_msec, e->dx, e->dy, e->scale, e->rotation);
}

void Devices::on_pinch_end(wlr_pointer_pinch_end_event *e) {
	if (client_has_pointer()) wlr_pointer_gestures_v1_send_pinch_end(gestures_, server_.seat, e->time_msec, e->cancelled);
}

void Devices::on_hold_begin(wlr_pointer_hold_begin_event *e) {
	server_.input->activity();
	if (client_has_pointer()) wlr_pointer_gestures_v1_send_hold_begin(gestures_, server_.seat, e->time_msec, e->fingers);
}

void Devices::on_hold_end(wlr_pointer_hold_end_event *e) {
	if (client_has_pointer()) wlr_pointer_gestures_v1_send_hold_end(gestures_, server_.seat, e->time_msec, e->cancelled);
}

} // namespace klara
