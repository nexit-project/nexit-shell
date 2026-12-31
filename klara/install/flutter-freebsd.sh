#!/bin/sh
# Builds Flutter for FreeBSD, with the engine library that Klara runs on, and
# installs the package "flutter". Usually called by install_freebsd.sh.
# Neither Google nor FreeBSD offers it: this is the port of
# github.com/rclenzi/freebsd-flutter, at one commit, plus one more target.
# Takes hours, about 20 GB of disk and 8 GB of memory. Options: --help
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/common.sh"
parse_args "$@"
[ "$(uname -s)" = FreeBSD ] || die "this is not FreeBSD"

PORT_URL=https://github.com/rclenzi/freebsd-flutter
PORT_COMMIT=14e91f555b4b16e7460f6324519515ebacf7ce4f # Flutter 3.50.4
EMBEDDER=flutter/shell/platform/embedder:flutter_engine
work="${KLARA_FLUTTER_WORK:-$HOME/.cache/klara-flutter}"
engine="${KLARA_ENGINE_DIR:-$work/engine}"
ports="${PORTSDIR:-/usr/ports}"

built() {
	for m in debug release; do
		for f in libflutter_engine.so flutter_embedder.h icudtl.dat; do [ -f "$engine/$m/$f" ] || return 1; done
	done
	[ -f "$engine/engine.version" ] && [ "$(cat "$engine/port.commit" 2>/dev/null)" = "$PORT_COMMIT" ]
}
if built && flutter_ok; then say "Flutter and its engine are already here"; exit 0; fi
[ "$(uname -m)" = amd64 ] || die "the port of Flutter is only for amd64"

say "Flutter and its engine from source, in $work"
if [ "$DRY_RUN" = 1 ]; then echo "+ fetch the ports tree and the port, build, install the package"; exit 0; fi
free="$(mkdir -p "$work" && df -Pk "$work" | awk 'NR == 2 { print int($4 / 1048576) }')"
[ "$free" -ge 20 ] || die "$work has $free GB free, about 20 are needed; KLARA_FLUTTER_WORK names another folder"
[ "$(($(sysctl -n hw.physmem) / 1073741824))" -ge 7 ] || warn "less than 8 GB of memory: the build may run out of it"

# The rules that every port is built with.
if [ ! -f "$ports/Mk/bsd.port.mk" ]; then
	ports="$work/ports"
	[ -f "$ports/Mk/bsd.port.mk" ] || run git clone --depth 1 https://git.FreeBSD.org/ports.git "$ports"
fi
if [ ! -d "$work/port/.git" ]; then run git clone "$PORT_URL" "$work/port"; fi
run git -C "$work/port" fetch origin
run git -C "$work/port" checkout --quiet --detach "$PORT_COMMIT"

port() {
	make -C "$work/port/devel/flutter" PORTSDIR="$ports" OVERLAYS="$work/port" BATCH=yes \
		WRKDIRPREFIX="$work/obj" DISTDIR="$work/distfiles" PACKAGES="$work/packages" "$@"
}
mkdir -p "$work/distfiles" "$work/packages"
# The port builds what "flutter build linux" needs. Klara is an embedder of its
# own and needs the plain library too.
debug="$(port -V TARGETS_debug)" release="$(port -V TARGETS_release)" src="$(port -V WRKSRC)" pkgfile="$(port -V PKGFILE)"
[ -n "$debug" ] && [ -n "$release" ] && [ -n "$src" ] && [ -n "$pkgfile" ] || die "cannot read the port in $work/port"
missing="$(port missing)" || die "cannot read what the port needs"
[ -z "$missing" ] || die "the port needs packages that are not here: $(echo $missing)"
run port TARGETS_debug="$debug $EMBEDDER" TARGETS_release="$release $EMBEDDER" build
run port package

for m in debug release; do
	mkdir -p "$engine/$m"
	cp "$src/engine/src/out/$m/libflutter_engine.so" "$src/engine/src/out/$m/flutter_embedder.h" "$engine/$m/"
	# The same file for both, as on Linux.
	cp "$(port -V WRKDIR)/artifacts/engine/linux-x64/icudtl.dat" "$engine/$m/"
done
cp "$src/bin/internal/engine.version" "$engine/engine.version"
as_root pkg add -f "$pkgfile"
echo "$PORT_COMMIT" >"$engine/port.commit"
built && flutter_ok || die "Flutter was built, but something is missing in $engine or PATH"
echo "Done. $work/obj may be deleted; keep $engine."
