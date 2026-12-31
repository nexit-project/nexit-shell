#!/bin/sh
# Klara on FreeBSD, all in one: installs what is missing, prepares the screen
# and starts the desktop. Run it on a console, as yourself. Options: --help
set -eu
root="$(cd "$(dirname "$0")" && pwd)"
. "$root/install/common.sh" # say, warn, die, have, run, as_root

usage() {
	cat <<'U'
./freebsd.sh          installs what is missing, then starts Klara
  --setup        only install and prepare; do not start
  --run          only start what is installed
  --update       build and install again (after git pull), then start
  --window       start in a window of the desktop that runs now
  -y, --yes      do not ask the package manager's questions
  -h, --help     this text
The first time takes hours: Flutter is built from source (20 GB, 8 GB memory).
U
}

mode=all update=0
for a in "$@"; do
	case "$a" in
	--setup) mode=setup ;;
	--run) mode=run ;;
	--update) update=1 ;;
	--window) mode=window ;;
	-y | --yes) YES=1 ;;
	-h | --help) usage; exit 0 ;;
	*) usage >&2; die "unknown option: $a" ;;
	esac
done
[ "$(uname -s)" = FreeBSD ] || die "this is for FreeBSD; on Linux use ./make.sh"
[ "$(id -u)" != 0 ] || die "run it as yourself, not as root"
bin="${PREFIX:-/usr/local}/bin"
me="$(id -un)"

need_root() {
	if have sudo || have doas; then return; fi
	cat >&2 <<N
Neither sudo nor doas is here. As root (su -), once:
  pkg install sudo
  echo '%wheel ALL=(ALL:ALL) ALL' >/usr/local/etc/sudoers.d/wheel
  pw groupmod wheel -m $me
Then log out, log in and run this again.
N
	exit 1
}

# The driver of the graphics card, by the maker of the card.
driver() {
	case "$(pciconf -l | sed -n '/^vgapci/s/.*[[:space:]]vendor=0x\([0-9a-f]*\).*/\1/p' | tr '\n' ' ')" in
	*1002*) echo amdgpu ;;
	*8086*) echo i915kms ;;
	esac
}

prepare() {
	say "Screen, D-Bus and seat"
	if ! ls /dev/dri/card* >/dev/null 2>&1; then
		d="$(driver)"
		[ -n "$d" ] || die "no driver known for this graphics card; load one (see the package drm-kmod) and run this again"
		# At every start only once it is known to load.
		as_root kldload "$d" || die "the driver $d does not load; is FreeBSD up to date (freebsd-update)?"
		as_root sysrc kld_list+="$d"
	fi
	for s in dbus seatd; do
		as_root sysrc "${s}_enable=YES"
		service "$s" status >/dev/null 2>&1 || as_root service "$s" start
	done
	case " $(id -Gn "$me") " in *" video "*) ;; *) as_root pw groupmod video -m "$me" ;; esac
}

start() {
	[ -x "$bin/klara-session" ] || die "Klara is not installed; run ./freebsd.sh"
	[ -z "${WAYLAND_DISPLAY:-}${DISPLAY:-}" ] || die "a desktop runs here already; use --window, or a console (Ctrl+Alt+F2)"
	ls /dev/dri/card* >/dev/null 2>&1 || die "no /dev/dri/card*: the graphics driver is not loaded; run ./freebsd.sh --setup"
	# Without a name: the groups of this login, not those of the next.
	case " $(id -Gn) " in *" video "*) ;; *) die "you are in the group video from the next login on: log out, log in and run ./freebsd.sh --run" ;; esac
	log="$HOME/klara-session.log"
	say "Starting Klara; Super+Shift+Q leaves it. Its log: $log"
	code=0
	"$bin/klara-session" >"$log" 2>&1 || code=$?
	[ "$code" = 0 ] && return
	tail -n 30 "$log" >&2
	die "Klara ended with status $code; all of it is in $log"
}

if [ "$mode" = window ]; then
	[ -n "${WAYLAND_DISPLAY:-}${DISPLAY:-}" ] || die "no desktop runs here; start without --window"
	[ -x "$root/klara/build/klara" ] || die "Klara is not built; run ./freebsd.sh --setup"
	exec bash "$root/klara/tools/run-nested.sh"
fi
if [ "$mode" != run ]; then
	if [ "$update" = 1 ] || [ ! -x "$bin/klara-session" ]; then
		need_root
		# Also after an update: what is there already is left alone.
		if [ "$YES" = 1 ]; then sh "$root/make.sh" --deps --yes; else sh "$root/make.sh" --deps; fi
	fi
	need_root
	prepare
fi
if [ "$mode" = setup ]; then say "Ready: ./freebsd.sh --run"; else start; fi
