#!/usr/bin/env bash
# Installs Klara as a session: sudo session/install.sh
# Build first (see README.md). It does not touch your login manager; what to
# change is printed at the end. DESTDIR and PREFIX work as usual.
# Remove: sudo session/install.sh --uninstall
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
PREFIX="${PREFIX:-/usr/local}"
D="${DESTDIR:-}"
bin="$PREFIX/bin" share="$PREFIX/share/klara" lib="$PREFIX/lib/klara"
# Where the system looks for sessions, portals and D-Bus services.
freebsd=0 sys=/usr etc=/etc root_group=root
if [ "$(uname -s)" = FreeBSD ]; then freebsd=1 sys=/usr/local etc=/usr/local/etc root_group=wheel; fi
programs=(klara skal klara-session klara-greeter klara-report appd sessiond podctl)

if [ "${1:-}" = --uninstall ]; then
	if grep -qs "$bin/klara-greeter" "$D$etc/greetd/config.toml"; then
		echo "greetd still uses klara-greeter; change $D$etc/greetd/config.toml first, or nobody can log in" >&2
		exit 1
	fi
	for p in "${programs[@]}" ttbusd; do rm -f "$D$bin/$p"; done
	rm -rf "$D$share" "$D$lib"
	rm -f "$D$PREFIX/libexec/klara-checkpass"
	rm -f "$D$PREFIX/share/themes/Klara"
	rm -f "$D$sys/share/xdg-desktop-portal/klara-portals.conf" "$D$sys/share/xdg-desktop-portal/portals/klara.portal" "$D$sys/share/dbus-1/services/org.klara.Apps1.service"
	rm -f "$D$sys/share/wayland-sessions/klara.desktop" "$D$etc/pam.d/klara" "$D$etc/greetd/klara.toml" "$D/usr/lib/modules-load.d/klara.conf"
	echo "Klara is removed. People's files and settings stay."
	exit 0
fi

need() { [ -e "$1" ] || { echo "missing $1; build it: $2" >&2; exit 1; }; }
engine="$root/klara/third_party/flutter-engine/current"
need "$root/klara/build/klara" "ninja -C klara/build"
need "$root/klara/build/skal" "ninja -C klara/build"
need "$engine/libflutter_engine.so" "klara/tools/build-sora.sh"
# The engine and Sora must be of one kind: both release, or both debug.
case "$(readlink "$engine")" in
*-release)
	sora="$root/sora/build/release/flutter_assets" app="$root/sora/build/release/lib/libapp.so"
	need "$app" "klara/tools/build-sora.sh"
	;;
*)
	sora="$root/sora/build/flutter_assets" app=
	need "$sora/kernel_blob.bin" "klara/tools/build-sora.sh --debug"
	;;
esac
[ "$freebsd" = 0 ] || need "$root/klara/build/klara-checkpass" "ninja -C klara/build"
for p in appd sessiond podctl; do need "$root/Pod/bin/$p" "(cd Pod && go build -o bin/ ./cmd/...)"; done
if [ -z "$D" ] && [ "$(id -u)" != 0 ]; then
	echo "run it with sudo (or set DESTDIR)" >&2
	exit 1
fi

install -d "$D$bin" "$D$share" "$D$lib" "$D$sys/share/wayland-sessions" "$D$sys/share/xdg-desktop-portal/portals" "$D$sys/share/dbus-1/services" "$D$etc/pam.d"
# install(1) unlinks first, so a running Klara keeps its old files.
install -m755 "$root/klara/build/klara" "$root/klara/build/skal" "$root/session/klara-session" "$root/session/klara-greeter" "$root/session/klara-report" \
	"$root"/Pod/bin/{appd,sessiond,podctl} "$D$bin/"
rm -f "$D$bin/ttbusd" # of an older Klara
if [ "$freebsd" = 1 ]; then
	# Checks the password for the lock screen; only root can (checkpass.c).
	install -d "$D$PREFIX/libexec"
	if [ -n "$D" ]; then
		install -m4555 "$root/klara/build/klara-checkpass" "$D$PREFIX/libexec/"
	else
		install -m4555 -o root -g wheel "$root/klara/build/klara-checkpass" "$PREFIX/libexec/"
	fi
	# These two are about greetd and systemd.
	rm -f "$D$bin/klara-greeter" "$D$bin/klara-report"
fi
install -m644 "$engine/libflutter_engine.so" "$D$lib/"
if [ -n "$app" ]; then install -m644 "$app" "$D$lib/libapp.so"; else rm -f "$D$lib/libapp.so"; fi
install -m644 "$engine/icudtl.dat" "$root/session/klara-env.sh" "$D$share/"
# The look of GTK and Qt programs.
rm -rf "$D$share/style" "$D$lib/qt"
cp -r "$root/style" "$D$share/style"
chmod -R u=rwX,go=rX "$D$share/style"
[ -n "$D" ] || chown -R "root:$root_group" "$share/style"
install -d "$D$PREFIX/share/themes"
ln -sfn "$share/style/data/themes/Klara" "$D$PREFIX/share/themes/Klara"
if compgen -G "$root/klara/build/styles/libklarastyle*.so" >/dev/null; then
	install -d "$D$lib/qt/styles"
	install -m755 "$root"/klara/build/styles/libklarastyle*.so "$D$lib/qt/styles/"
else
	echo "no Qt look: install qt6-base-dev (and qtbase5-dev) and build Klara again if you want it" >&2
fi
if [ -e "$root/klara/build/gtk/libklaramenus.so" ]; then
	install -d "$D$lib/qt/gtk"
	install -m755 "$root/klara/build/gtk/libklaramenus.so" "$D$lib/qt/gtk/"
else
	echo "GTK 3 programs keep their menu bars: install libdbusmenu-gtk3-dev and build Klara again if you want them in the Pane" >&2
fi
rm -rf "$D$share/wallpapers"
install -d "$D$share/wallpapers"
install -m644 "$root"/assets/wallpapers/*.jpg "$D$share/wallpapers/"
rm -rf "$D$share/flutter_assets.new"
cp -r "$sora" "$D$share/flutter_assets.new"
chmod -R u=rwX,go=rX "$D$share/flutter_assets.new"
[ -n "$D" ] || chown -R "root:$root_group" "$share/flutter_assets.new"
rm -rf "$D$share/flutter_assets"
mv "$D$share/flutter_assets.new" "$D$share/flutter_assets"

greeter=_greetd
getent passwd _greetd >/dev/null || ! getent passwd greeter >/dev/null || greeter=greeter
fill() { sed -e "s|@BIN@|$bin|g" -e "s|@GREETER@|$greeter|g" "$1" >"$2"; chmod 644 "$2"; }
fill "$root/session/klara.desktop.in" "$D$sys/share/wayland-sessions/klara.desktop"
# podctl also works outside Klara: D-Bus starts appd when it is called.
# Not sessiond: it belongs to one login session, and klara-session keeps it.
fill "$root/session/dbus/org.klara.Apps1.service.in" "$D$sys/share/dbus-1/services/org.klara.Apps1.service"
# Which portals serve Klara: screenshots and screen sharing need the wlr one.
install -m644 "$root/session/portal/klara-portals.conf" "$D$sys/share/xdg-desktop-portal/"
install -m644 "$root/session/portal/klara.portal" "$D$sys/share/xdg-desktop-portal/portals/"
if [ "$freebsd" = 0 ]; then
	# The way to the brightness of external monitors. Who may use it is up to the
	# udev rule of ddcutil: the person at the screen.
	install -d "$D/usr/lib/modules-load.d"
	echo i2c-dev >"$D/usr/lib/modules-load.d/klara.conf"
	chmod 644 "$D/usr/lib/modules-load.d/klara.conf"
	[ -n "$D" ] || modprobe i2c-dev 2>/dev/null || true
	install -d "$D$etc/greetd"
	fill "$root/session/greetd.toml.in" "$D$etc/greetd/klara.toml"
fi
if [ -e "$D$etc/pam.d/klara" ]; then
	echo "kept $D$etc/pam.d/klara"
elif [ "$freebsd" = 1 ]; then
	install -m644 "$root/session/pam-freebsd" "$D$etc/pam.d/klara"
elif [ -e /etc/pam.d/common-auth ]; then
	install -m644 "$root/session/pam-debian" "$D$etc/pam.d/klara"
elif [ -e /etc/pam.d/system-auth ]; then
	install -m644 "$root/session/pam-system-auth" "$D$etc/pam.d/klara"
else
	echo "no known PAM setup: the lock screen will use /etc/pam.d/login" >&2
fi
if [ "$freebsd" = 0 ] && [ -z "$D" ] && getent passwd "$greeter" >/dev/null; then
	install -d -m755 -o "$greeter" /var/cache/klara-greeter
fi

echo "Installed in $D$PREFIX."
echo "Any login manager now offers “Klara”."
if [ "$freebsd" = 1 ]; then
	echo "Without one: log in on a console and run klara-session."
else
	echo "For Klara's own login screen see session/README.md."
fi
