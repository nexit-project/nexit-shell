// Copies of what is on the screens, for Sora.
//
// "screenshot" (shell.h) asks for all of them. Each comes, as it is shown
// next, as a message on "klara/screenshot", binary, native byte order:
//   i32 x, y, w, h   where the screen is, in logical px
//   u32 width, height
//   width × height × 4 bytes BGRA, upright
// The answer to the call follows after the last.
#pragma once

#include <cstdint>
#include <functional>
#include <vector>

#include "wayland.h"

namespace klara {

struct Server;

class Screenshot {
 public:
	explicit Screenshot(Server &server);

	// `done` gets whether there is a copy of every screen.
	void take(std::function<void(bool ok)> done);
	bool wants(const wlr_output *output) const;
	// `buffer` is about to be shown on `output`, which is at `box`.
	void copy(wlr_output *output, wlr_buffer *buffer, const wlr_box &box);

 private:
	void finish(bool ok);

	Server &server_;
	std::vector<const wlr_output *> waiting_;
	std::function<void(bool)> done_;
	Timer timeout_;
};

} // namespace klara
