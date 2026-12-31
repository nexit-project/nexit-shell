#!/bin/sh
# Dependencies of Klara on openSUSE (Tumbleweed, Leap 16). Options: --help
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/common.sh"
parse_args "$@"
have zypper || die "this is not an openSUSE system"

say "Packages"
# Building
set -- gcc gcc-c++ make meson ninja cmake clang lld pkgconf-pkg-config git curl ca-certificates \
	unzip zip xz tar gzip python3 go \
	wlroots-0_17-devel wayland-devel wayland-protocols-devel libxkbcommon-devel libpixman-1-0-devel \
	libdrm-devel libinput-devel Mesa-libEGL-devel Mesa-libGLESv2-devel libgbm-devel libxcb-devel xcb-util-wm-devel \
	gtk3-devel libdbusmenu-gtk3-devel qt6-base-devel libqt5-qtbase-devel
# Running: AppImages, D-Bus, X11 programs, session, applets, portals
set -- "$@" squashfs fuse3 libfuse2 dbus-1 dbus-1-daemon xwayland Mesa-dri \
	accountsservice polkit pkexec NetworkManager NetworkManager-openvpn bluez upower udisks2 ddcutil pipewire wireplumber \
	xdg-desktop-portal xdg-desktop-portal-gtk xdg-desktop-portal-wlr xdg-utils
# The sound applet is as happy with PulseAudio, and the two exclude each other.
rpm -q pulseaudio >/dev/null 2>&1 || set -- "$@" pipewire-pulseaudio
[ "$GREETER" = 0 ] || set -- "$@" greetd
if [ "$YES" = 1 ]; then
	as_root zypper --non-interactive install "$@"
else
	as_root zypper install "$@"
fi

install_go
install_flutter
check_build_deps
next_steps
