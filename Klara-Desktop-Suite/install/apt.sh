# Ubuntu and Debian (sourced by install_ubuntu.sh and install_debian.sh).

candidate() { LC_ALL=C apt-cache policy "$1" 2>/dev/null | sed -n 's/^ *Candidate: //p' | grep -v '^(none)$' || true; }

install_apt() {
	have apt-get || die "this is not a Debian or Ubuntu system"
	say "Packages"
	as_root apt-get update

	meson_version="$(candidate meson)"
	version_ge "${meson_version:-0}" 1.1 ||
		die "this release is too old (meson ${meson_version:-missing}, needs 1.1); use Ubuntu 24.04 or Debian 13, or newer"

	# Building
	set -- build-essential meson ninja-build cmake clang lld pkg-config git curl ca-certificates \
		unzip zip xz-utils python3 \
		libwayland-dev libwayland-bin wayland-protocols libxkbcommon-dev libpixman-1-dev libdrm-dev libinput-dev \
		libegl-dev libgles-dev libgbm-dev libxcb1-dev libxcb-icccm4-dev libxcb-ewmh-dev \
		libgtk-3-dev libdbusmenu-gtk3-dev qt6-base-dev qtbase5-dev
	# Running: AppImages, D-Bus, X11 programs, session, applets, portals
	set -- "$@" squashfs-tools fuse3 dbus dbus-user-session xwayland libgl1-mesa-dri \
		accountsservice polkitd pkexec network-manager network-manager-openvpn bluez upower udisks2 ddcutil pipewire pipewire-pulse wireplumber \
		xdg-desktop-portal xdg-desktop-portal-gtk xdg-desktop-portal-wlr xdg-utils
	if [ -n "$(candidate libfuse2t64)" ]; then set -- "$@" libfuse2t64; else set -- "$@" libfuse2; fi
	[ "$GREETER" = 0 ] || set -- "$@" greetd

	from_source=0
	case "$(candidate libwlroots-dev)" in
	0.17.* | *:0.17.*) set -- "$@" libwlroots-dev ;;
	*)
		from_source=1
		set -- "$@" libseat-dev libudev-dev hwdata libdisplay-info-dev libliftoff-dev \
			libxcb-composite0-dev libxcb-dri3-dev libxcb-present-dev libxcb-render0-dev \
			libxcb-render-util0-dev libxcb-res0-dev libxcb-shm0-dev libxcb-xfixes0-dev libxcb-xinput-dev
		;;
	esac
	[ "$YES" = 0 ] || set -- -y "$@"
	as_root apt-get install "$@"
	[ "$from_source" = 0 ] || build_wlroots
}
