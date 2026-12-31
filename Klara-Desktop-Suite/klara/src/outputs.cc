#include "outputs.h"

#include <algorithm>
#include <cmath>
#include <optional>
#include <utility>

#include "content.h"
#include "devices.h"
#include "flutter.h"
#include "input.h"
#include "layers.h"
#include "lock.h"
#include "screenshot.h"
#include "server.h"
#include "shell.h"

namespace klara {

namespace {

bool usable(double scale) { return scale >= 0.5 && scale <= 4; }

// A state to fill and commit.
class State {
 public:
	State() { wlr_output_state_init(&state_); }
	State(const State &) = delete;
	State &operator=(const State &) = delete;
	~State() { wlr_output_state_finish(&state_); }
	wlr_output_state *operator&() { return &state_; }

 private:
	wlr_output_state state_;
};

} // namespace

// What a screen should be.
struct Outputs::Wish {
	bool on = true;
	int width = 0, height = 0, mhz = 0; // 0: what it likes best
	double scale = 1;
	int transform = 0; // wl_output_transform
	std::optional<std::pair<int, int>> at; // none yet: to the right of the others
};

class Outputs::Output {
 public:
	Output(Outputs &all, wlr_output *wlr, const Wish &wish) : wlr(wlr), wish(wish), all_(all), server_(all.server_) {
		frame_.connect<&Output::on_frame>(wlr->events.frame, this);
		request_state_.connect<&Output::on_request_state>(wlr->events.request_state, this);
		destroy_.connect<&Output::on_destroy>(wlr->events.destroy, this);
	}
	~Output() { hide(); }

	// Whether the screen can do that; then, with `commit`, it does.
	bool apply(const Wish &w, bool commit) const {
		State state;
		wlr_output_state_set_enabled(&state, w.on);
		if (w.on) {
			if (wlr_output_mode *mode = mode_for(w)) wlr_output_state_set_mode(&state, mode);
			else if (w.width > 0 && w.height > 0) wlr_output_state_set_custom_mode(&state, w.width, w.height, w.mhz);
			else wlr_output_state_set_custom_mode(&state, server_.options.width, server_.options.height, 0); // nested window
			wlr_output_state_set_scale(&state, float(w.scale));
			wlr_output_state_set_transform(&state, wl_output_transform(w.transform));
		}
		return commit ? wlr_output_commit_state(wlr, &state) : wlr_output_test_state(wlr, &state);
	}

	void set_scale(double scale) const {
		if (std::abs(wlr->scale - scale) < 0.001) return;
		State state;
		wlr_output_state_set_scale(&state, float(scale));
		wlr_output_commit_state(wlr, &state);
	}

	// Its part of the scene.
	void place(int x, int y) {
		wlr_output_layout_output *at = wlr_output_layout_add(server_.output_layout, wlr, x, y);
		if (!scene_output_) {
			scene_output_ = wlr_scene_output_create(server_.scene, wlr);
			wlr_scene_output_layout_add_output(server_.scene_layout, at, scene_output_);
		}
	}

	void hide() {
		if (!scene_output_) return;
		wlr_scene_output_destroy(std::exchange(scene_output_, nullptr));
		wlr_output_layout_remove(server_.output_layout, wlr);
	}

	// With the next frame: a commit in between could meet a page flip.
	void tint_changed() {
		if (!wlr_output_get_gamma_size(wlr)) return;
		tint_dirty_ = true;
		wlr_output_schedule_frame(wlr);
	}

	// Tells one monitor from another, also at another connector.
	std::string monitor() const {
		std::string s;
		for (const char *part : {wlr->make, wlr->model, wlr->serial}) {
			if (part && *part) s += (s.empty() ? "" : " ") + std::string(part);
		}
		return s.empty() ? wlr->name : s;
	}

	bool built_in() const {
		const std::string_view n = wlr->name;
		return n.starts_with("eDP") || n.starts_with("LVDS") || n.starts_with("DSI");
	}

	wlr_output *const wlr;
	Wish wish;
	wlr_box box = {}; // empty while not in use

 private:
	wlr_output_mode *mode_for(const Wish &w) const {
		if (!w.width) return wlr_output_preferred_mode(wlr);
		wlr_output_mode *best = nullptr, *m;
		wl_list_for_each(m, &wlr->modes, link) {
			if (m->width != w.width || m->height != w.height) continue;
			if (!best || std::abs(m->refresh - w.mhz) < std::abs(best->refresh - w.mhz)) best = m;
		}
		return best;
	}

	void on_frame() {
		if (!scene_output_) return;
		const bool shown = tint_dirty_ || server_.screenshot->wants(wlr) ? compose() : wlr_scene_output_commit(scene_output_, nullptr);
		clock_gettime(CLOCK_MONOTONIC, &now_);
		// As wlr_scene_output_send_frame_done, but not to clients that Sora is
		// just about to draw: the picture it gets should still be what is on
		// screen.
		wlr_scene_output_for_each_buffer(scene_output_, [](wlr_scene_buffer *buffer, int, int, void *data) {
			auto *self = static_cast<Output *>(data);
			if (buffer->primary_output != self->scene_output_) return;
			const wlr_scene_surface *s = wlr_scene_surface_try_from_buffer(buffer);
			const Toplevel *t = s ? self->server_.shell->of(s->surface) : nullptr;
			if (t && t->picture.held && t->placed) return;
			wlr_scene_buffer_send_frame_done(buffer, &self->now_);
		}, this);
		if (shown) server_.lock->frame_shown(wlr);
	}

	// Leaves the frame without it if the screen does not take it.
	void add_tint(wlr_output_state *state) {
		tint_dirty_ = false;
		const size_t size = wlr_output_get_gamma_size(wlr);
		if (size < 2) return;
		std::array<std::vector<uint16_t>, 3> ramp;
		for (size_t c = 0; c < ramp.size(); c++) {
			ramp[c].resize(size);
			for (size_t i = 0; i < size; i++) ramp[c][i] = uint16_t(std::lround(65535.0 * double(i) / double(size - 1) * all_.tint_[c]));
		}
		if (!wlr_output_state_set_gamma_lut(state, size, ramp[0].data(), ramp[1].data(), ramp[2].data())) return;
		if (wlr_output_test_state(wlr, state)) return;
		wlr_log(WLR_ERROR, "klara: %s does not take a colour table", wlr->name);
		state->committed &= ~uint32_t(WLR_OUTPUT_STATE_GAMMA_LUT);
	}

	// A frame with something extra: a copy for a screenshot, a new tint.
	bool compose() {
		const bool copy = server_.screenshot->wants(wlr);
		wlr_damage_ring_add_whole(&scene_output_->damage_ring); // else there may be no picture
		State state;
		// Composited: the buffer of a client that would go to the screen as it
		// is may not be readable.
		bool &direct = scene_output_->scene->direct_scanout;
		const bool before = std::exchange(direct, direct && !copy);
		const bool built = wlr_scene_output_build_state(scene_output_, &state, nullptr);
		direct = before;
		if (!built) return false;
		if (copy && (&state)->committed & WLR_OUTPUT_STATE_BUFFER) server_.screenshot->copy(wlr, (&state)->buffer, box);
		if (tint_dirty_) add_tint(&state);
		return wlr_output_commit_state(wlr, &state);
	}

	void on_request_state(wlr_output_event_request_state *e) { // the nested window has a new size
		wlr_output_commit_state(wlr, e->state);
		if (e->state->committed & WLR_OUTPUT_STATE_MODE) {
			wish.width = wlr->width;
			wish.height = wlr->height;
		}
		all_.arrange();
	}

	void on_destroy() { all_.remove(this); }

	Outputs &all_;
	Server &server_;
	wlr_scene_output *scene_output_ = nullptr;
	timespec now_ = {};
	bool tint_dirty_ = false;
	Listener frame_, request_state_, destroy_;
};

Outputs::Outputs(Server &server) : server_(server) {
	new_output_.connect<&Outputs::on_new_output>(server.backend->events.new_output, this);
}

Outputs::~Outputs() = default;

wlr_output *Outputs::primary() const {
	return primary_ ? primary_->wlr : nullptr;
}

std::vector<wlr_output *> Outputs::all() const {
	std::vector<wlr_output *> list;
	for (const auto &o : outputs_) {
		if (o->wish.on) list.push_back(o->wlr);
	}
	return list;
}

Outputs::Output *Outputs::find(const wlr_output *wlr) const {
	const auto it = std::ranges::find_if(outputs_, [&](const auto &o) { return o->wlr == wlr; });
	return it == outputs_.end() ? nullptr : it->get();
}

wlr_box Outputs::box(const wlr_output *output) const {
	const Output *o = find(output);
	if (!o || wlr_box_empty(&o->box)) o = primary_;
	return o ? o->box : wlr_box{.x = 0, .y = 0, .width = server_.width, .height = server_.height};
}

wlr_box Outputs::box_at(double x, double y) const {
	const Output *best = primary_;
	double least = INFINITY;
	for (const auto &o : outputs_) {
		if (!o->wish.on || wlr_box_empty(&o->box)) continue;
		double nx, ny;
		wlr_box_closest_point(&o->box, x, y, &nx, &ny);
		if (const double d = std::hypot(nx - x, ny - y); d < least) {
			least = d;
			best = o.get();
		}
	}
	return box(best ? best->wlr : nullptr);
}

wlr_output *Outputs::for_touch(std::string_view name) const {
	for (const auto &o : outputs_) {
		if (o->wish.on && name == o->wlr->name) return o->wlr;
	}
	for (const auto &o : outputs_) {
		if (o->wish.on && o->built_in()) return o->wlr;
	}
	return primary();
}

void Outputs::on_new_output(wlr_output *wlr) {
	wlr_output_init_render(wlr, server_.allocator, server_.renderer);
	auto output = std::make_unique<Output>(*this, wlr, Wish{.scale = server_.scale});
	if (!output->apply(output->wish, true)) {
		wlr_log(WLR_ERROR, "klara: cannot enable screen %s", wlr->name);
		return;
	}
	wlr_log(WLR_INFO, "klara: screen %s (%s), %dx%d", wlr->name, output->monitor().c_str(), wlr->width, wlr->height);
	outputs_.push_back(std::move(output));
	arrange();
}

void Outputs::remove(const Output *output) {
	if (output == primary_) primary_ = nullptr;
	if (server_.layers) server_.layers->screen_gone(output->wlr);
	erase_owned(outputs_, output);
	// The one that was switched off is needed now.
	if (!outputs_.empty() && std::ranges::none_of(outputs_, [](const auto &o) { return o->wish.on; })) {
		Output &o = *outputs_.front();
		o.wish.on = o.apply({.scale = o.wish.scale}, true);
		o.wish.width = o.wish.height = 0;
	}
	arrange();
}

void Outputs::arrange() {
	std::vector<Output *> on;
	for (const auto &o : outputs_) {
		if (o->wish.on) on.push_back(o.get());
		else o->box = {}, o->hide();
	}
	if (on.empty()) return; // waits for one; Sora stays as it is
	if (!primary_ || !primary_->wish.on) {
		primary_ = on.front();
		wlr_log(WLR_INFO, "klara: %s is the primary screen", primary_->wlr->name);
	}

	const auto size = [](Output &o) { wlr_output_effective_resolution(o.wlr, &o.box.width, &o.box.height); };
	primary_->set_scale(primary_->wish.scale);
	size(*primary_);
	if (mirror_) {
		for (Output *o : on) {
			o->box = {.x = 0, .y = 0, .width = primary_->box.width, .height = primary_->box.height};
			if (o == primary_) continue;
			// The whole desktop must fit; the rest of the screen stays black.
			int w, h;
			wlr_output_transformed_resolution(o->wlr, &w, &h);
			o->set_scale(std::min(double(w) / o->box.width, double(h) / o->box.height));
		}
	} else {
		for (Output *o : on) {
			o->set_scale(o->wish.scale);
			size(*o);
		}
		int right = 0;
		for (Output *o : on) {
			if (!o->wish.at) continue;
			std::tie(o->box.x, o->box.y) = *o->wish.at;
			right = std::max(right, o->box.x + o->box.width);
		}
		for (Output *o : on) {
			if (o->wish.at) continue;
			o->box.x = right;
			o->box.y = 0;
			right += o->box.width;
		}
	}
	int left = INT32_MAX, top = INT32_MAX, right = INT32_MIN, bottom = INT32_MIN;
	double scale = 0;
	for (Output *o : on) {
		left = std::min(left, o->box.x);
		top = std::min(top, o->box.y);
		right = std::max(right, o->box.x + o->box.width);
		bottom = std::max(bottom, o->box.y + o->box.height);
		if (!mirror_ || o == primary_) scale = std::max(scale, o->wish.scale);
	}
	for (Output *o : on) {
		o->box.x -= left;
		o->box.y -= top;
		o->place(o->box.x, o->box.y);
		if (tint_ != std::array<double, 3>{1, 1, 1}) o->tint_changed(); // it may be new
	}

	const int w = right - left, h = bottom - top;
	int pw = int(std::lround(w * scale)), ph = int(std::lround(h * scale));
	if (on.size() == 1 || mirror_) wlr_output_transformed_resolution(primary_->wlr, &pw, &ph); // exactly
	if (w <= 0 || h <= 0) return;
	const bool resized = w != server_.width || h != server_.height || pw != server_.px_width || ph != server_.px_height || scale != server_.scale;
	server_.width = w;
	server_.height = h;
	server_.px_width = pw;
	server_.px_height = ph;
	server_.scale = scale;

	std::string now = describe();
	if (now == told_) return;
	told_ = std::move(now);
	server_.flutter->invoke("screens", told_);
	if (resized) server_.flutter->send_metrics();
	server_.input->load_cursor_theme();
	server_.input->devices().map_touch();
	if (server_.layers) server_.layers->arrange();
	if (server_.lock) server_.lock->resize();
	server_.input->refresh_pointer();
}

std::string Outputs::describe() const {
	std::string list = "[";
	for (const auto &o : outputs_) {
		std::string modes = "[";
		wlr_output_mode *m;
		wl_list_for_each(m, &o->wlr->modes, link) {
			if (modes.size() > 1) modes += ",";
			modes += "[" + std::to_string(m->width) + "," + std::to_string(m->height) + "," + std::to_string(m->refresh) + "]";
		}
		if (list.size() > 1) list += ",";
		const bool on = o->wish.on;
		list += JsonObject()
			.add("name", o->wlr->name)
			.add("monitor", o->monitor())
			.add("builtIn", o->built_in())
			.add("on", on)
			.add("primary", o.get() == primary_)
			.add("x", o->box.x).add("y", o->box.y).add("w", o->box.width).add("h", o->box.height)
			.add("scale", o->wish.scale)
			.add("transform", o->wish.transform)
			.add("width", on ? o->wlr->width : 0).add("height", on ? o->wlr->height : 0).add("mhz", on ? o->wlr->refresh : 0)
			.raw("modes", modes + "]")
			.text();
	}
	return JsonObject().add("width", server_.width).add("height", server_.height).add("scale", server_.scale)
		.add("mirror", mirror_).raw("screens", list + "]").text();
}

bool Outputs::tint(const Json &args) {
	// Never so dark that nobody finds the way back.
	const auto part = [&](std::string_view key) { return std::clamp(args[key].number(1), 0.1, 1.0); };
	tint_ = {part("r"), part("g"), part("b")};
	bool any = false;
	for (const auto &o : outputs_) {
		if (!o->wish.on) continue;
		o->tint_changed();
		any |= wlr_output_get_gamma_size(o->wlr) > 0;
	}
	return any;
}

bool Outputs::configure(const Json &args) {
	std::vector<std::pair<Output *, Wish>> next;
	Output *primary = primary_;
	bool any = false;
	for (const auto &o : outputs_) {
		Wish w = o->wish;
		for (const Json &s : args["screens"].items()) {
			if (s["name"].text() != o->wlr->name) continue;
			w.on = s["on"].boolean().value_or(w.on);
			w.width = std::clamp(s["width"].integer(w.width), 0, 16384);
			w.height = std::clamp(s["height"].integer(w.height), 0, 16384);
			w.mhz = std::max(s["mhz"].integer(w.mhz), 0);
			if (const double scale = s["scale"].number(w.scale); usable(scale)) w.scale = scale;
			w.transform = std::clamp(s["transform"].integer(w.transform), 0, 7);
			if (!s["x"].is_null() && !s["y"].is_null()) {
				w.at = {std::clamp(s["x"].integer(), -32768, 32768), std::clamp(s["y"].integer(), -32768, 32768)};
			}
			if (s["primary"].boolean().value_or(false)) primary = o.get();
		}
		if (!o->apply(w, false)) {
			wlr_log(WLR_ERROR, "klara: %s cannot do %dx%d", o->wlr->name, w.width, w.height);
			return false;
		}
		any |= w.on;
		next.emplace_back(o.get(), w);
	}
	if (!any) return false; // nothing to see it on

	// Off first: that may free what another one needs.
	std::ranges::stable_sort(next, {}, [](const auto &n) { return n.second.on; });
	bool ok = true;
	for (auto &[o, w] : next) {
		if (o->apply(w, true)) {
			o->wish = w;
		} else {
			wlr_log(WLR_ERROR, "klara: %s did not take its new settings", o->wlr->name);
			ok = false;
		}
	}
	primary_ = primary;
	mirror_ = args["mirror"].boolean().value_or(mirror_);
	arrange();
	return ok;
}

} // namespace klara
