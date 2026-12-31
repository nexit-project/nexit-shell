# Shared by the install_*.sh scripts (sourced, not run). Plain sh: FreeBSD has
# no bash until we install it.
set -eu

WLROOTS_VERSION=0.17.4 # klara/meson.build wants >=0.17, <0.18
WLROOTS_SHA256=d3190d19d03446955e68a92c77d4c74af78384b0db39a85a0b1582adc80f36d1
GO_MIN=1.27 # Pod/go.mod
FLUTTER_VERSION=3.50.3 # one that klara/tools/engine-release.sha256 names
FLUTTER_DIR="${FLUTTER_DIR:-$HOME/flutter}"

DRY_RUN=0 YES=0 GREETER=0 SDKS=1

say() { printf '\n==> %s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

usage() {
	cat <<'U'
Installs everything needed to build and run Klara.
  -y, --yes      do not ask the package manager's questions
  -n, --dry-run  only print what would be done
  --greeter      also install greetd, for Klara's own login screen
  --no-sdk       leave out Go and Flutter where they come from their websites
  -h, --help     this text
FLUTTER_DIR says where Flutter goes (default: ~/flutter).
Run it as yourself; it asks for the password when it needs root.
U
}

parse_args() {
	for a in "$@"; do
		case "$a" in
		-y | --yes) YES=1 ;;
		-n | --dry-run) DRY_RUN=1 ;;
		--greeter) GREETER=1 ;;
		--no-sdk) SDKS=0 ;;
		-h | --help) usage; exit 0 ;;
		*) usage >&2; die "unknown option: $a" ;;
		esac
	done
	# Flutter would end up in root's home, or belong to root.
	if [ -n "${SUDO_USER:-}" ] && [ "$(id -u)" = 0 ]; then
		die "run it without sudo"
	fi
}

run() {
	printf '+ %s\n' "$*"
	[ "$DRY_RUN" = 1 ] || "$@"
}

as_root() {
	if [ "$(id -u)" = 0 ]; then run "$@"
	elif have sudo; then run sudo "$@"
	elif have doas; then run doas "$@"
	else die "needs root: install sudo or doas, or run it as root"; fi
}

# version_ge A B: is A at least B? Only numbers and dots count.
version_ge() {
	awk -v a="$1" -v b="$2" 'BEGIN {
		n = split(a, x, /[^0-9]+/); m = split(b, y, /[^0-9]+/)
		for (i = 1; i <= m; i++) { if (x[i]+0 > y[i]+0) exit 0; if (x[i]+0 < y[i]+0) exit 1 }
		exit 0 }'
}

make_tmp() {
	[ -z "${tmp:-}" ] || return 0
	tmp="$(mktemp -d)"
	trap 'rm -rf "$tmp"' EXIT
	trap 'exit 130' INT TERM
}

# fetch URL FILE SHA256
fetch() {
	curl -fL --retry 3 -o "$2" "$1" || die "cannot download $1"
	echo "$3  $2" | sha256sum -c - >/dev/null || die "wrong checksum: $1"
}

# FreeBSD has the version in its name.
wlroots_ok() {
	have pkg-config || return 1
	pkg-config --exists 'wlroots >= 0.17' 'wlroots < 0.18' 2>/dev/null || pkg-config --exists wlroots-0.17 2>/dev/null
}

# For systems that only package a newer wlroots. It goes in /usr/local; the
# packaged one has another name (wlroots-0.18) and stays as it is.
build_wlroots() {
	if wlroots_ok; then say "wlroots 0.17 is already here"; return; fi
	say "wlroots $WLROOTS_VERSION from source, into /usr/local"
	if [ "$DRY_RUN" = 1 ]; then echo "+ download, build and install it"; return; fi
	make_tmp
	fetch "https://gitlab.freedesktop.org/wlroots/wlroots/-/releases/$WLROOTS_VERSION/downloads/wlroots-$WLROOTS_VERSION.tar.gz" \
		"$tmp/wlroots.tar.gz" "$WLROOTS_SHA256"
	tar -xzf "$tmp/wlroots.tar.gz" -C "$tmp"
	src="$tmp/wlroots-$WLROOTS_VERSION"
	run meson setup "$src/build" "$src" --prefix=/usr/local --buildtype=release -Dwerror=false \
		-Dexamples=false -Drenderers=gles2 -Dbackends=drm,libinput,x11 -Dxwayland=enabled
	run ninja -C "$src/build"
	as_root meson install -C "$src/build" --no-rebuild
	as_root ldconfig
	wlroots_ok || die "wlroots was installed, but pkg-config does not find it"
}

go_ok() {
	have go || return 1
	# From /, so that no go.mod makes it look for another toolchain.
	v="$(cd / && go env GOVERSION 2>/dev/null)" || return 1
	version_ge "${v#go}" "$GO_MIN"
}

install_go() {
	if go_ok; then say "Go is already here: $(cd / && go env GOVERSION)"; return; fi
	[ "$SDKS" = 1 ] || { warn "Go $GO_MIN or newer is missing (--no-sdk)"; return; }
	if [ -x /usr/local/go/bin/go ]; then
		v="$(cd / && /usr/local/go/bin/go env GOVERSION)"
		version_ge "${v#go}" "$GO_MIN" ||
			die "/usr/local/go is $v, Pod needs $GO_MIN; remove it (sudo rm -rf /usr/local/go) and run this again"
	else
		say "Go from go.dev, into /usr/local/go"
		if [ "$DRY_RUN" = 1 ]; then echo "+ download and unpack it"; return; fi
		case "$(uname -m)" in
		x86_64) arch=amd64 ;;
		aarch64) arch=arm64 ;;
		*) die "no Go download for $(uname -m)" ;;
		esac
		make_tmp
		curl -fsSL --retry 3 -o "$tmp/go.json" 'https://go.dev/dl/?mode=json' || die "cannot reach go.dev"
		set -- $(python3 - "$tmp/go.json" "$arch" <<'P'
import json, sys
for r in json.load(open(sys.argv[1])):  # newest first
    for f in r["files"]:
        if r["stable"] and (f["os"], f["arch"], f["kind"]) == ("linux", sys.argv[2], "archive"):
            print(f["filename"], f["sha256"])
            sys.exit()
P
		)
		[ $# = 2 ] || die "go.dev lists no Go for linux-$arch"
		fetch "https://go.dev/dl/$1" "$tmp/go.tar.gz" "$2"
		as_root tar -C /usr/local --no-same-owner -xzf "$tmp/go.tar.gz"
	fi
	for p in go gofmt; do
		[ -e "/usr/local/bin/$p" ] || as_root ln -s "/usr/local/go/bin/$p" "/usr/local/bin/$p"
	done
	hash -r
	[ "$DRY_RUN" = 1 ] || go_ok || warn "an older go comes first in PATH; put /usr/local/go/bin before it"
}

# In WSL the Flutter of Windows is in PATH too; it cannot build for Linux.
flutter_ok() {
	case "$(command -v flutter || true)" in
	"" | /mnt/[a-z]/*) return 1 ;;
	esac
}

install_flutter() {
	if flutter_ok; then say "Flutter is already here: $(command -v flutter)"; return; fi
	if [ -x "$FLUTTER_DIR/bin/flutter" ]; then say "Flutter is already in $FLUTTER_DIR"; return; fi
	[ "$SDKS" = 1 ] || { warn "Flutter is missing (--no-sdk)"; return; }
	if [ "$(uname -m)" != x86_64 ]; then
		warn "Flutter and its engine are only downloaded for x86_64; install Flutter yourself"
		return
	fi
	say "Flutter $FLUTTER_VERSION, into $FLUTTER_DIR"
	if [ "$DRY_RUN" = 1 ]; then echo "+ download and unpack it"; return; fi
	[ ! -e "$FLUTTER_DIR" ] || die "$FLUTTER_DIR exists but is not Flutter; set FLUTTER_DIR"
	make_tmp
	base=https://storage.googleapis.com/flutter_infra_release/releases
	curl -fsSL --retry 3 -o "$tmp/flutter.json" "$base/releases_linux.json" || die "cannot reach $base"
	set -- $(python3 - "$tmp/flutter.json" "$FLUTTER_VERSION" <<'P'
import json, sys
d = json.load(open(sys.argv[1]))
for r in d["releases"]:
    if r["version"] == sys.argv[2] and r["channel"] == "stable" and r.get("dart_sdk_arch", "x64") == "x64":
        print(r["archive"], r["sha256"])
        break
P
	)
	[ $# = 2 ] || die "no Flutter $FLUTTER_VERSION in the list of releases"
	# Beside its destination: /tmp may be too small for it.
	mkdir -p "$(dirname "$FLUTTER_DIR")"
	part="$(mktemp -d "$FLUTTER_DIR.XXXXXX")"
	trap 'rm -rf "$tmp" "$part"' EXIT
	fetch "$base/$1" "$part/flutter.tar.xz" "$2"
	tar -xJf "$part/flutter.tar.xz" -C "$part"
	mv "$part/flutter" "$FLUTTER_DIR"
	rm -rf "$part"
}

# The same names klara/meson.build and sora/linux ask for.
check_build_deps() {
	[ "$DRY_RUN" = 0 ] || return 0
	say "Checking"
	missing=
	for m in wayland-server wayland-client wayland-protocols xkbcommon pixman-1 libdrm libinput egl glesv2 gbm \
		xcb xcb-icccm xcb-ewmh gtk+-3.0; do
		pkg-config --exists "$m" || missing="$missing $m"
	done
	wlroots_ok || missing="$missing wlroots-0.17"
	for p in meson ninja wayland-scanner git curl unzip zip python3 unsquashfs mksquashfs; do
		have "$p" || missing="$missing $p"
	done
	[ -z "$missing" ] || die "still missing:$missing"
	echo "All build dependencies are here."
}

next_steps() {
	if ! flutter_ok; then
		say "Put Flutter in PATH, also in ~/.profile:"
		echo "  export PATH=\"$FLUTTER_DIR/bin:\$PATH\""
	fi
	say "Now build Klara, from the root of the repository:"
	cat <<N
  klara/tools/build-sora.sh
  meson setup klara/build klara && ninja -C klara/build
  (cd Pod && go build -o bin/ ./cmd/...)
  klara/tools/run-nested.sh -s klara/build/klara-demo-client
N
}
