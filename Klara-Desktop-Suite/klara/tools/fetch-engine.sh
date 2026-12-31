#!/usr/bin/env bash
# Puts the Flutter embedder engine that matches the Flutter SDK, its header and
# icudtl.dat in third_party/flutter-engine, and makes it the current one.
#   usage: tools/fetch-engine.sh release|debug <engine-sha>
# Usually called by build-sora.sh, which knows the SHA.
#
# Google publishes this library only as a debug build. The release one comes
# from github.com/ardera/flutter-ci (the builds of flutter-pi) and is taken only
# if its checksum is in engine-release.sha256.
#
# On FreeBSD both come from install/flutter-freebsd.sh, which builds them.
set -euo pipefail
kind="${1:-}" sha="${2:-}"
case "$kind" in release | debug) ;; *) sha= ;; esac
[ -n "$sha" ] || { echo "usage: $0 release|debug <engine-sha>" >&2; exit 1; }
here="$(cd "$(dirname "$0")/.." && pwd)"
engines="$here/third_party/flutter-engine"
base="https://storage.googleapis.com/flutter_infra_release/flutter/$sha/linux-x64"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

complete() { [ -f "$1/libflutter_engine.so" ] && [ -f "$1/flutter_embedder.h" ] && [ -f "$1/icudtl.dat" ]; }

fetch_debug() {
	out="$engines/$sha"
	! complete "$out" || return 0
	mkdir -p "$out"
	curl -fL --retry 3 -o "$tmp/embedder.zip" "$base/linux-x64-embedder.zip"
	curl -fL --retry 3 -o "$tmp/artifacts.zip" "$base/artifacts.zip"
	unzip -o -q "$tmp/embedder.zip" -d "$out"
	unzip -o -q -j "$tmp/artifacts.zip" icudtl.dat -d "$out"
}

copy_freebsd() {
	built="${KLARA_ENGINE_DIR:-$HOME/.cache/klara-flutter/engine}"
	if ! complete "$built/$kind" || [ "$(cat "$built/engine.version" 2>/dev/null)" != "$sha" ]; then
		echo "No $kind engine for this Flutter ($sha) in $built." >&2
		echo "Build it with install/flutter-freebsd.sh." >&2
		exit 1
	fi
	out="$engines/freebsd-$sha"
	[ "$kind" = debug ] || out="$out-release"
	mkdir -p "$out"
	cp "$built/$kind/flutter_embedder.h" "$built/$kind/icudtl.dat" "$built/$kind/libflutter_engine.so" "$out/"
}

fetch_release() {
	out="$engines/$sha-release"
	! complete "$out" || return 0
	sum="$(awk -v e="$sha" '$2 == e { print $1 }' "$here/tools/engine-release.sha256")"
	if [ -z "$sum" ]; then
		echo "No known release engine for this Flutter ($sha)." >&2
		echo "Use a Flutter named in klara/tools/engine-release.sha256, or build with --debug." >&2
		exit 1
	fi
	fetch_debug # the header and icudtl.dat are the same
	curl -fL --retry 3 -o "$tmp/engine.tar.xz" \
		"https://github.com/ardera/flutter-ci/releases/download/engine/$sha/engine-x64-generic-release.tar.xz"
	echo "$sum  $tmp/engine.tar.xz" | sha256sum -c --quiet || { echo "the release engine is not the known one" >&2; exit 1; }
	tar -xJf "$tmp/engine.tar.xz" -C "$tmp" libflutter_engine.so
	out="$engines/$sha-release"
	mkdir -p "$out"
	cp "$engines/$sha/flutter_embedder.h" "$engines/$sha/icudtl.dat" "$tmp/libflutter_engine.so" "$out/"
}

if [ "$(uname -s)" = FreeBSD ]; then copy_freebsd; else "fetch_$kind"; fi
ln -sfn "$(basename "$out")" "$engines/current"
echo "Flutter engine: $kind, $sha"
