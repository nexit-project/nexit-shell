#!/usr/bin/env bash
# Run Klara as a nested compositor (WSLg or any Wayland/X11 session) with the
# Sora that klara/tools/build-sora.sh built last, release or debug. Build first:
# klara/tools/build-sora.sh [--debug] && meson setup klara/build klara &&
# ninja -C klara/build. For AppImages also build Pod:
# (cd Pod && go build -o bin/ ./cmd/...); its daemons run as long as Klara does.
set -euo pipefail
# Klara, its services and the programs talk over the session D-Bus.
if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && [ ! -S "${XDG_RUNTIME_DIR:-/nonexistent}/bus" ]; then
	command -v dbus-run-session >/dev/null || { echo "run-nested: no session D-Bus; install dbus" >&2; exit 1; }
	exec dbus-run-session -- "$0" "$@"
fi
root="$(cd "$(dirname "$0")/../.." && pwd)"
export KLARA_DEMO_CLIENT="${KLARA_DEMO_CLIENT:-$root/klara/build/klara-demo-client}"
# Terminal programs started by others open a window of Skal.
export KLARA_TERMINAL="${KLARA_TERMINAL:-$root/klara/build/skal}"
export KLARA_WALLPAPERS="${KLARA_WALLPAPERS:-$root/assets/wallpapers}"
pids=()
# GTK and Qt programs in the look of the desktop, as long as Klara runs.
style="$root/style" qt_plugins="$root/klara/build"
. "$style/klara-style.sh"
cleanup() { klara_style_end; [ ${#pids[@]} -eq 0 ] || kill "${pids[@]}" 2>/dev/null || true; }
trap cleanup EXIT
klara_style_begin
if [ -x "$root/Pod/bin/appd" ]; then
	# If the desktop around us has them already, these wait behind them.
	"$root/Pod/bin/appd" & pids+=($!)
	# Lock screen, power and accounts. These are the real ones of this computer.
	[ ! -x "$root/Pod/bin/sessiond" ] || { "$root/Pod/bin/sessiond" & pids+=($!); }
else
	echo "run-nested: Pod is not built, no AppImages" >&2
fi
engine="$root/klara/third_party/flutter-engine/current"
case "$(readlink "$engine")" in
*-release) sora=(--assets "$root/sora/build/release/flutter_assets" --app "$root/sora/build/release/lib/libapp.so") ;;
*) sora=(--assets "$root/sora/build/flutter_assets") ;;
esac
"$root/klara/build/klara" "${sora[@]}" --icu "$engine/icudtl.dat" \
	"$@"
