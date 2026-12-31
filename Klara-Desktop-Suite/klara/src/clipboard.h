// The clipboard for Sora: the "flutter/platform" calls Clipboard.setData,
// getData and hasStrings, backed by the Wayland selection, so text travels
// between the shell and its clients in both directions.
//
// Reading and writing go through pipes with a program at the other end, which
// may be slow, and the text may be large. So this has a thread of its own
// with an event loop for all pipes at once; it also turns the text into JSON.
// Only the selection itself is for the main thread.
//
// Each text that is copied is also told to Sora ("copied"), for its history,
// and each picture: the PNG file as a binary message on "klara/clipboard".
#pragma once

#include <memory>
#include <string>
#include <string_view>
#include <vector>

#include "flutter_embedder.h"
#include "json.h"
#include "threads.h"
#include "wayland.h"

struct wlr_data_source;

namespace klara {

struct Server;

class Clipboard {
 public:
	using Reply = const FlutterPlatformMessageResponseHandle *;
	using Text = std::shared_ptr<const std::string>;

	explicit Clipboard(Server &server);
	~Clipboard();

	// False: not a clipboard call.
	bool call(std::string_view method, const Json &args, Reply reply);
	// Offers a PNG file. It may be deleted afterwards. False if it cannot be read.
	bool set_picture(const std::string &path);

 private:
	struct Read { // where a text goes
		Reply reply; // null: the history
		size_t max;
		bool picture = false; // only for the history
	};
	class Transfer;
	class Source;

	void set_text(std::string text);
	void get_text(Reply reply);
	void read(wlr_data_source *source, const char *type, Read to);
	void on_selection();
	// On the thread.
	template <typename What>
	void start(int fd, What what);
	// No text: null.
	void answer(Read to, const std::string *text);

	Server &server_;
	Listener selection_;
	std::vector<std::unique_ptr<Transfer>> transfers_; // of the thread
	LoopThread thread_{"klara-clipboard"}; // last, so that it ends first
};

} // namespace klara
