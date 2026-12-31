#!/bin/sh
# Builds all of Klara and installs it as a session. Options: --help
set -eu
root="$(cd "$(dirname "$0")" && pwd)"
. "$root/install/common.sh" # say, die, have, run, as_root, go_ok, flutter_ok

usage() {
	cat <<'U'
Builds Klara, Skal, Sora and Pod, and installs them (session/install.sh).
  --deps         first install what is needed to build (install/install.sh)
  -y, --yes      with --deps: do not ask the package manager's questions
  --build-only   build, but do not install
  --debug        Sora in debug mode: slower, but it can be inspected
  --clean        delete the earlier builds first
  --uninstall    remove the installed Klara and stop
  -h, --help     this text
PREFIX (default: /usr/local) and DESTDIR work as usual.
FLUTTER_DIR says where Flutter is, if it is not in PATH (default: ~/flutter).
Run it as yourself; it asks for the password when it needs root.
U
}

# sudo drops the environment, so the two folders are named again.
session_install() {
	set -- env PREFIX="${PREFIX:-/usr/local}" DESTDIR="${DESTDIR:-}" bash "$root/session/install.sh" "$@"
	if [ -n "${DESTDIR:-}" ]; then run "$@"; else as_root "$@"; fi
}

deps=0 debug=0 build_only=0 clean=0 uninstall=0
for a in "$@"; do
	case "$a" in
	--deps) deps=1 ;;
	-y | --yes) YES=1 ;;
	--build-only) build_only=1 ;;
	--debug) debug=1 ;;
	--clean) clean=1 ;;
	--uninstall) uninstall=1 ;;
	-h | --help) usage; exit 0 ;;
	*) usage >&2; die "unknown option: $a" ;;
	esac
done
case "$(uname -s)" in Linux | FreeBSD) ;; *) die "Klara is built on Linux (or in WSL) and FreeBSD" ;; esac
# The builds would belong to root, and Flutter is in the person's home.
if [ -n "${SUDO_USER:-}" ] && [ "$(id -u)" = 0 ]; then die "run it without sudo"; fi

if [ "$uninstall" = 1 ]; then
	session_install --uninstall
	exit 0
fi

if [ "$deps" = 1 ]; then
	if [ "$YES" = 1 ]; then sh "$root/install/install.sh" --yes; else sh "$root/install/install.sh"; fi
fi

# Where install/install.sh puts them, if they are not in PATH.
flutter_ok || PATH="$FLUTTER_DIR/bin:$PATH"
go_ok || PATH="/usr/local/go/bin:$PATH"
export PATH
missing=
for p in bash meson ninja wayland-scanner pkg-config curl unzip xz; do have "$p" || missing="$missing $p"; done
wlroots_ok || missing="$missing wlroots-0.17"
flutter_ok || missing="$missing flutter"
go_ok || missing="$missing go-$GO_MIN"
[ -z "$missing" ] || die "missing:$missing; run ./make.sh --deps"

if [ "$clean" = 1 ]; then
	say "Deleting the earlier builds"
	run rm -rf "$root/klara/build" "$root/sora/build" "$root/Pod/bin"
fi

say "Sora and the Flutter engine"
if [ "$debug" = 1 ]; then set -- --debug; else set --; fi
run bash "$root/klara/tools/build-sora.sh" "$@"

say "Klara and Skal"
if [ -f "$root/klara/build/build.ninja" ]; then
	run meson setup --reconfigure "$root/klara/build" "$root/klara" # finds a newly installed Qt
else
	run meson setup --buildtype=debugoptimized "$root/klara/build" "$root/klara"
fi
run ninja -C "$root/klara/build"

say "Pod"
cd "$root/Pod"
run go build -o bin/ ./cmd/...

if [ "$build_only" = 1 ]; then
	say "Built. ./make.sh installs it; to try it in a window: klara/tools/run-nested.sh"
	exit 0
fi
say "Installing"
session_install
