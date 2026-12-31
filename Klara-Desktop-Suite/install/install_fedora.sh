#!/bin/sh
# Dependencies of Klara on Fedora. Options: --help
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/common.sh"
parse_args "$@"
have dnf || die "this is not a Fedora system"

say "Packages"
# Building
set -- gcc gcc-c++ make meson ninja-build cmake clang lld pkgconf-pkg-config git curl ca-certificates \
	unzip zip xz python3 \
	wlroots0.17-devel wayland-devel wayland-protocols-devel libxkbcommon-devel pixman-devel libdrm-devel libinput-devel \
	mesa-libEGL-devel libglvnd-devel mesa-libgbm-devel libxcb-devel xcb-util-wm-devel \
	gtk3-devel libdbusmenu-gtk3-devel qt6-qtbase-devel qt5-qtbase-devel
# Running: AppImages, D-Bus, X11 programs, session, applets, portals
set -- "$@" squashfs-tools fuse3 fuse-libs dbus-daemon xorg-x11-server-Xwayland mesa-dri-drivers \
	accountsservice polkit NetworkManager NetworkManager-openvpn bluez upower udisks2 ddcutil pipewire wireplumber \
	xdg-desktop-portal xdg-desktop-portal-gtk xdg-desktop-portal-wlr xdg-utils
# The sound applet is as happy with PulseAudio, and the two exclude each other.
rpm -q pulseaudio >/dev/null 2>&1 || set -- "$@" pipewire-pulseaudio
[ "$GREETER" = 0 ] || set -- "$@" greetd
[ "$YES" = 0 ] || set -- -y "$@"
as_root dnf install "$@"

install_go # Fedora's own may be older than Pod needs
install_flutter
check_build_deps
next_steps
