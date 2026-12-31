# Shared by klara-session and klara-greeter (sourced, not run).
here="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
share="$(dirname "$here")/share/klara"
lib="$(dirname "$here")/lib/klara"
export KLARA_WALLPAPERS="${KLARA_WALLPAPERS:-$share/wallpapers}"

# Some login managers throw away what a session prints. The journal keeps it,
# limits its size and only shows it to this person: klara-report reads it there.
# KLARA_JOURNAL=0 leaves it in the terminal.
to_journal() { # NAME ARGS...: starts this script again, once
	local name="$1"
	shift
	if [ -z "${KLARA_JOURNAL:-}" ] && [ -S /run/systemd/journal/stdout ] && command -v systemd-cat >/dev/null; then
		KLARA_JOURNAL=1 exec systemd-cat -t "$name" "$here/$name" "$@"
	fi
	unset KLARA_JOURNAL
}

# The layout chosen for the whole computer, unless the person set their own.
if [ -r /etc/default/keyboard ] && [ -z "${XKB_DEFAULT_LAYOUT:-}" ]; then
	. /etc/default/keyboard
	export XKB_DEFAULT_MODEL="${XKBMODEL:-}" XKB_DEFAULT_LAYOUT="${XKBLAYOUT:-us}"
	export XKB_DEFAULT_VARIANT="${XKBVARIANT:-}" XKB_DEFAULT_OPTIONS="${XKBOPTIONS:-}"
fi

# No VM service: it would let any program of this person into the shell, and
# past the lock screen.
run_klara() { # last command of the script, or in the background
	[ ! -e "$lib/libapp.so" ] || set -- --app "$lib/libapp.so" "$@" # not in a debug build
	exec "$here/klara" --no-vm-service --assets "$share/flutter_assets" --icu "$share/icudtl.dat" "$@"
}
