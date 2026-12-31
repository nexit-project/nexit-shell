#include "screenshot.h"

#include <drm_fourcc.h>

#include <algorithm>
#include <cstddef>
#include <cstring>
#include <memory>

#include "flutter.h"
#include "outputs.h"
#include "server.h"

namespace klara {

Screenshot::Screenshot(Server &server) : server_(server), timeout_(server.loop, [this] { finish(false); }) {}

void Screenshot::take(std::function<void(bool)> done) {
	if (done_ || server_.covered()) return done(false);
	for (wlr_output *o : server_.outputs->all()) {
		if (!o->enabled) continue; // asleep
		if (server_.outputs->mirrored() && o != server_.outputs->primary()) continue; // the same again
		waiting_.push_back(o);
		wlr_output_schedule_frame(o);
	}
	done_ = std::move(done);
	if (waiting_.empty()) return finish(false);
	timeout_.set(1000); // a screen may go away
}

bool Screenshot::wants(const wlr_output *output) const {
	return std::ranges::find(waiting_, output) != waiting_.end();
}

void Screenshot::finish(bool ok) {
	timeout_.stop();
	waiting_.clear();
	if (const auto done = std::exchange(done_, nullptr)) done(ok);
}

void Screenshot::copy(wlr_output *output, wlr_buffer *buffer, const wlr_box &box) {
	if (server_.covered()) return finish(false); // locked meanwhile
	const int bw = buffer->width, bh = buffer->height;
	int w, h;
	wlr_output_transformed_resolution(output, &w, &h);
	std::unique_ptr<uint32_t[]> raw(new uint32_t[size_t(bw) * size_t(bh)]);
	bool ok = wlr_renderer_begin_with_buffer(server_.renderer, buffer);
	if (ok) {
		ok = wlr_renderer_read_pixels(server_.renderer, DRM_FORMAT_ARGB8888, uint32_t(bw) * 4, uint32_t(bw), uint32_t(bh), 0, 0, 0, 0, raw.get());
		wlr_renderer_end(server_.renderer);
	}
	if (!ok || int64_t(w) * h != int64_t(bw) * bh) {
		wlr_log(WLR_ERROR, "klara: cannot copy the screen %s", output->name);
		return finish(false);
	}

	const int32_t head[] = {box.x, box.y, box.width, box.height, w, h};
	const size_t size = sizeof(head) + size_t(w) * size_t(h) * 4;
	std::unique_ptr<std::byte[]> message(new std::byte[size]);
	memcpy(message.get(), head, sizeof(head));
	auto *to = reinterpret_cast<uint32_t *>(message.get() + sizeof(head));
	// The buffer lies as the panel does. Where in it the pixel at 0,0 is, and
	// how far the next one to the right and below are:
	const wl_output_transform t = wlr_output_transform_invert(output->transform);
	const auto at = [&](int x, int y) {
		const wlr_box one = {.x = x, .y = y, .width = 1, .height = 1};
		wlr_box in;
		wlr_box_transform(&in, &one, t, w, h);
		return ptrdiff_t(in.y) * bw + in.x;
	};
	const ptrdiff_t first = at(0, 0), right = w > 1 ? at(1, 0) - first : 0, down = h > 1 ? at(0, 1) - first : 0;
	for (int y = 0; y < h; y++) {
		const uint32_t *from = raw.get() + first + y * down;
		for (int x = 0; x < w; x++) *to++ = from[x * right] | 0xff000000; // a screen has no alpha
	}
	server_.flutter->send_binary("klara/screenshot", reinterpret_cast<const uint8_t *>(message.get()), size);
	std::erase(waiting_, output);
	if (waiting_.empty()) finish(true);
}

} // namespace klara
