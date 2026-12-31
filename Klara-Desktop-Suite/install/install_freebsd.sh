#!/bin/sh
# Dependencies of Klara on FreeBSD 14 and 15. Options: --help
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/common.sh"
parse_args "$@"
[ "$(uname -s)" = FreeBSD ] || die "this is not FreeBSD"

# A new system has no pkg yet and asks whether to fetch it.
[ "$YES" = 0 ] || as_root env ASSUME_ALWAYS_YES=yes pkg bootstrap

# lang/dart is new: the quarterly packages, which FreeBSD uses at first, may
# not have it yet, and their Go is too old for Pod.
if [ "$SDKS" = 1 ] && [ "$DRY_RUN" = 0 ] && ! have dart; then
	as_root pkg update
	if [ -z "$(pkg rquery -U '%v' dart 2>/dev/null)" ]; then
		cat >&2 <<'N'
The package "dart" is not in the packages this system uses (quarterly).
Switch to the latest ones, as root, and run this again:
  mkdir -p /usr/local/etc/pkg/repos
  sed 's|/quarterly|/latest|' /etc/pkg/FreeBSD.conf >/usr/local/etc/pkg/repos/FreeBSD.conf
  pkg update -f && pkg upgrade
N
		die "no package dart"
	fi
fi

say "Packages"
# Building; the C++ compiler is in the base system
set -- bash meson ninja cmake pkgconf git curl unzip zip python3 go \
	wlroots017 wayland wayland-protocols libxkbcommon pixman libdrm libinput mesa-libs libglvnd evdev-proto \
	libxcb xcb-util-wm gtk3 libdbusmenu qt6-base qt5-core qt5-gui qt5-widgets qt5-buildtools qt5-qmake
# Flutter is built from source with these (flutter-freebsd.sh)
[ "$SDKS" = 0 ] || set -- "$@" dart gn libepoxy fontconfig
# Running: D-Bus, X11 programs, session, applets, portals
set -- "$@" squashfs-tools dbus xwayland mesa-dri seatd drm-kmod \
	accountsservice polkit upower bsdisks pipewire wireplumber \
	xdg-desktop-portal xdg-desktop-portal-gtk xdg-desktop-portal-wlr xdg-utils
[ "$GREETER" = 0 ] || warn "FreeBSD has no greetd package; left out"
[ "$YES" = 0 ] || set -- -y "$@"
as_root pkg install "$@"

check_build_deps
if [ "$SDKS" = 1 ]; then
	if [ "$DRY_RUN" = 1 ]; then sh "$here/flutter-freebsd.sh" --dry-run; else sh "$here/flutter-freebsd.sh"; fi
else
	warn "Flutter is left out (--no-sdk); install/flutter-freebsd.sh builds it"
fi

say "Once, for the screen, D-Bus and the seat (as root):"
cat <<N
  sysrc dbus_enable=YES seatd_enable=YES
  sysrc kld_list+=i915kms      # Intel; AMD: amdgpu
  pw groupmod video -m $(id -un)
  service dbus start; service seatd start
Then restart, so that the driver and the group are in force.
N
next_steps
echo "Or all at once: ./make.sh. AppImages do not run on FreeBSD."
