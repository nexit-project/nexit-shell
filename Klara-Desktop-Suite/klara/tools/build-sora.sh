#!/usr/bin/env bash
# Builds Sora and fetches the Flutter engine that runs it.
#   (nothing)  release: machine code, in sora/build/release
#   --debug    for development: asserts and the Dart VM service, in sora/build
# run-nested.sh and session/install.sh take the kind that was built last.
set -euo pipefail
case "${1:-}" in
"") kind=release ;;
--debug) kind=debug ;;
*) echo "usage: $0 [--debug]" >&2; exit 1 ;;
esac
root="$(cd "$(dirname "$0")/../.." && pwd)"
bin="$(dirname "$(readlink -f "$(command -v flutter)")")"
cd "$root/sora"
flutter pub get
# After pub get: a new Flutter writes these when it first runs.
sha="$(cat "$bin/internal/engine.version" 2>/dev/null || cat "$bin/cache/engine.stamp")" ||
	{ echo "cannot tell which engine $bin uses" >&2; exit 1; }
if [ "$kind" = release ]; then
	[ "$(uname -s)" = FreeBSD ] || flutter precache --linux # gen_snapshot; its port has it
	flutter assemble --output=build/release -dTargetPlatform=linux-x64 -dBuildMode=release \
		-dTargetFile=lib/main.dart -dTreeShakeIcons=true release_bundle_linux-x64_assets
else
	flutter build bundle --debug
fi
# Last, so that a failed build leaves the earlier pair in place.
bash "$root/klara/tools/fetch-engine.sh" "$kind" "$sha"
