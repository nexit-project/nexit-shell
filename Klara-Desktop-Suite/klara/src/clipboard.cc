#include "clipboard.h"

#include <fcntl.h>

#include <array>
#include <cerrno>
#include <cstring>
#include <fstream>
#include <iterator>
#include <span>

#include "flutter.h"
#include "server.h"
#include "wayland.h"

namespace klara {

namespace {

constexpr int64_t TIMEOUT_MS = 2000; // without any progress
constexpr size_t TEXT_MAX = 16 << 20;
constexpr size_t HISTORY_MAX = 256 << 10; // of one text
constexpr size_t PICTURE_MAX = 16 << 20;  // of one PNG
constexpr std::array PNG_TYPES = {"image/png"};
constexpr std::string_view PNG_START = "\x89PNG";

constexpr std::array TEXT_TYPES = {
	"text/plain;charset=utf-8", "UTF8_STRING", "text/plain", "TEXT", "STRING",
};

bool offers(const wlr_data_source *source, const char *type) {
	const auto *begin = static_cast<char **>(source->mime_types.data);
	const auto *end = begin + source->mime_types.size / sizeof(char *);
	return std::any_of(begin, end, [&](const char *offered) { return !strcmp(offered, type); });
}

const char *text_type_of(const wlr_data_source *source) {
	if (!source) return nullptr;
	for (const char *type : TEXT_TYPES) {
		if (offers(source, type)) return type;
	}
	return nullptr;
}

} // namespace

// One pipe being read or written, on the thread.
class Clipboard::Transfer {
 public:
	Transfer(Clipboard &owner, Fd fd, Text write) : Transfer(owner, std::move(fd), WL_EVENT_WRITABLE) { write_ = std::move(write); }
	Transfer(Clipboard &owner, Fd fd, Read to) : Transfer(owner, std::move(fd), WL_EVENT_READABLE) { to_ = to; }
	~Transfer() {
		if (io_) wl_event_source_remove(io_);
	}

	// Not if it is a plain file.
	bool works() const { return io_; }

	void finish(bool complete) {
		if (!write_) {
			// A NUL would end the text early for everyone else too.
			if (!to_.picture) read_.resize(std::min(read_.find('\0'), read_.size()));
			// Half a text is worse than none.
			owner_.answer(to_, complete ? &read_ : nullptr);
		}
		erase_owned(owner_.transfers_, this);
	}

 private:
	Transfer(Clipboard &owner, Fd fd, uint32_t mask)
		: owner_(owner), fd_(std::move(fd)), timer_(owner.thread_.loop(), [this] { finish(false); }) {
		fcntl(fd_.get(), F_SETFL, fcntl(fd_.get(), F_GETFL) | O_NONBLOCK);
		fcntl(fd_.get(), F_SETFD, FD_CLOEXEC);
		io_ = wl_event_loop_add_fd(owner.thread_.loop(), fd_.get(), mask, [](int, uint32_t, void *self) {
			auto *t = static_cast<Transfer *>(self);
			if (t->write_) t->write();
			else t->read();
			return 0;
		}, this);
		timer_.set(TIMEOUT_MS);
	}

	void write() {
		const ssize_t n = ::write(fd_.get(), write_->data() + done_, write_->size() - done_);
		if (n < 0 && (errno == EAGAIN || errno == EINTR)) return;
		if (n <= 0) return finish(false);
		done_ += size_t(n);
		if (done_ == write_->size()) finish(true);
		else timer_.set(TIMEOUT_MS);
	}

	void read() {
		const size_t had = read_.size();
		read_.resize(had + (64 << 10));
		const ssize_t n = ::read(fd_.get(), read_.data() + had, read_.size() - had);
		const int error = errno;
		read_.resize(had + size_t(std::max<ssize_t>(n, 0)));
		if (n < 0 && (error == EAGAIN || error == EINTR)) return;
		if (n <= 0) return finish(true);
		if (read_.size() > to_.max) return finish(false);
		timer_.set(TIMEOUT_MS);
	}

	Clipboard &owner_;
	Fd fd_;
	Timer timer_;
	wl_event_source *io_;
	Text write_;
	size_t done_ = 0;
	std::string read_;
	Read to_ = {};
};

template <typename What>
void Clipboard::start(int fd, What what) {
	Transfer &t = *transfers_.emplace_back(std::make_unique<Transfer>(*this, Fd(fd), std::move(what)));
	if (!t.works()) t.finish(false);
}

// ── what Sora copied, offered to clients ──────────────────────────────────

class Clipboard::Source {
 public:
	Source(Clipboard &owner, std::string data, std::span<const char *const> types)
		: owner_(owner), text_(std::make_shared<const std::string>(std::move(data))) {
		wlr_data_source_init(&base_, &impl);
		for (const char *type : types) {
			if (auto *p = static_cast<char **>(wl_array_add(&base_.mime_types, sizeof(char *)))) *p = strdup(type);
		}
	}

	static Source *of(wlr_data_source *base) {
		return base && base->impl == &impl ? reinterpret_cast<Source *>(base) : nullptr;
	}

	wlr_data_source *base() { return &base_; }
	const Text &text() const { return text_; }

 private:
	void send(int fd) {
		// The thread shares the text: the clipboard may change meanwhile.
		owner_.thread_.post([&owner = owner_, text = text_, fd] { owner.start(fd, text); });
	}

	static const wlr_data_source_impl impl;
	wlr_data_source base_ = {}; // first, so that this is one
	Clipboard &owner_;
	const Text text_;
};

const wlr_data_source_impl Clipboard::Source::impl = {
	.send = [](wlr_data_source *base, const char *, int32_t fd) { of(base)->send(fd); },
	.accept = nullptr,
	.destroy = [](wlr_data_source *base) { delete of(base); }, // the seat owns it
	.dnd_drop = nullptr,
	.dnd_finish = nullptr,
	.dnd_action = nullptr,
};

void Clipboard::set_text(std::string text) {
	wlr_seat_set_selection(server_.seat, (new Source(*this, std::move(text), TEXT_TYPES))->base(), wl_display_next_serial(server_.display));
}

bool Clipboard::set_picture(const std::string &path) {
	std::ifstream file(path, std::ios::binary);
	std::string data(std::istreambuf_iterator<char>(file), {});
	if (!data.starts_with(PNG_START)) return false;
	wlr_seat_set_selection(server_.seat, (new Source(*this, std::move(data), PNG_TYPES))->base(), wl_display_next_serial(server_.display));
	return true;
}

// ── what was copied ───────────────────────────────────────────────────────

void Clipboard::answer(Read to, const std::string *text) {
	if (!to.reply) {
		if (!text || text->empty() || text->size() > to.max) return;
		if (to.picture) {
			if (!text->starts_with(PNG_START)) return;
			server_.main->post([&server = server_, png = std::make_shared<const std::string>(*text)] {
				if (!server.locked) server.flutter->send_binary("klara/clipboard", reinterpret_cast<const uint8_t *>(png->data()), png->size());
			});
			return;
		}
		std::string json = "{\"text\":";
		json_quote(json, *text);
		json += "}";
		server_.main->post([&server = server_, json = std::move(json)] {
			if (!server.locked) server.flutter->invoke("copied", json);
		});
		return;
	}
	std::string json = "[null]";
	if (text) {
		json = "[{\"text\":";
		json_quote(json, *text);
		json += "}]";
	}
	server_.main->post([&server = server_, reply = to.reply, json = std::move(json)] { server.flutter->respond(reply, json); });
}

void Clipboard::get_text(Reply reply) {
	wlr_data_source *source = server_.seat->selection_source;
	if (const char *type = text_type_of(source)) read(source, type, {reply, TEXT_MAX});
	else server_.flutter->respond(reply, "[null]");
}

void Clipboard::read(wlr_data_source *source, const char *type, Read to) {
	if (const Source *own = Source::of(source)) {
		thread_.post([this, to, text = own->text()] { answer(to, text.get()); });
		return;
	}
	int fds[2];
	if (pipe2(fds, O_CLOEXEC) < 0) {
		if (to.reply) server_.flutter->respond(to.reply, "[null]");
		return;
	}
	thread_.post([this, to, fd = fds[0]] { start(fd, to); });
	wlr_data_source_send(source, type, fds[1]); // closes its end
}

void Clipboard::on_selection() {
	wlr_data_source *source = server_.seat->selection_source;
	// Password managers mark what nobody should keep.
	if (!source || server_.covered() || offers(source, "x-kde-passwordManagerHint")) return;
	if (const char *type = text_type_of(source)) read(source, type, {nullptr, HISTORY_MAX});
	else if (offers(source, PNG_TYPES[0])) read(source, PNG_TYPES[0], {nullptr, PICTURE_MAX, true});
}

bool Clipboard::call(std::string_view method, const Json &args, Reply reply) {
	// While locked nobody should find out or change what was copied.
	const bool locked = server_.locked;
	if (method == "Clipboard.setData") {
		if (!locked) set_text(args["text"].text());
		server_.flutter->respond(reply, "[null]");
	} else if (method == "Clipboard.getData") {
		if (locked) server_.flutter->respond(reply, "[null]");
		else get_text(reply);
	} else if (method == "Clipboard.hasStrings") {
		const bool any = !locked && text_type_of(server_.seat->selection_source);
		server_.flutter->respond(reply, any ? "[{\"value\":true}]" : "[{\"value\":false}]");
	} else {
		return false;
	}
	return true;
}

Clipboard::Clipboard(Server &server) : server_(server) {
	selection_.connect(server.seat->events.set_selection, [this] { on_selection(); });
}

Clipboard::~Clipboard() {
	selection_.disconnect();
	thread_.post([this] { transfers_.clear(); });
}

} // namespace klara
