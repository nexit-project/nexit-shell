// Screens. Together they are one desktop: each looks at its own part of the
// scene, and Sora, a single Flutter view, spans the box around all of them.
// One is the primary: Sora puts Pane, Dock and dialogs there. Or the others
// mirror it, scaled to fit.
//
// The corner of the box is always 0,0. Sora draws with the largest scale of
// all screens, so it is sharp on that one and scaled down on the others.
#pragma once

#include <array>
#include <memory>
#include <string>
#include <string_view>
#include <vector>

#include "json.h"
#include "wayland.h"

namespace klara {

struct Server;

class Outputs {
 public:
	explicit Outputs(Server &server);
	~Outputs();

	wlr_output *primary() const;
	bool mirrored() const { return mirror_; }
	std::vector<wlr_output *> all() const; // those in use
	// Where a screen is; the primary one if it is not in use.
	wlr_box box(const wlr_output *output) const;
	// That of the screen a point is on, or that is nearest.
	wlr_box box_at(double x, double y) const;
	// Screen of a touchscreen: the named one, else the one built in, else the
	// primary.
	wlr_output *for_touch(std::string_view name) const;

	std::string describe() const; // "screens" in shell.h
	bool configure(const Json &args); // false: nothing was changed
	// How much of red, green and blue (0..1) the screens show. False if none
	// of them can do that.
	bool tint(const Json &args);

 private:
	class Output;
	struct Wish;

	void on_new_output(wlr_output *wlr);
	void remove(const Output *output);
	Output *find(const wlr_output *wlr) const;
	void arrange(); // after any change

	Server &server_;
	std::vector<std::unique_ptr<Output>> outputs_; // in the order they came
	Output *primary_ = nullptr;
	bool mirror_ = false;
	std::array<double, 3> tint_ = {1, 1, 1};
	std::string told_;
	Listener new_output_;
};

} // namespace klara
