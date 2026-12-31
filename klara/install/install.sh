#!/bin/sh
# Installs the dependencies of Klara: finds out which system this is and runs
# its install_*.sh. The options are passed on; see --help.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"

ID= ID_LIKE=
if [ "$(uname -s)" = FreeBSD ]; then
	ID=freebsd
elif [ -r /etc/os-release ]; then
	. /etc/os-release
fi

platform=
# The system itself first, then what it is based on (Mint: "ubuntu debian").
for id in $ID $ID_LIKE; do
	case "$id" in
	ubuntu | debian | fedora | freebsd) platform=$id ;;
	opensuse*) platform=opensuse ;;
	esac
	[ -z "$platform" ] || break
done
# RHEL and its kin say "fedora" too, but lack most of the packages.
case " $ID $ID_LIKE " in *" rhel "* | *" centos "*) platform= ;; esac

if [ -z "$platform" ]; then
	echo "error: unknown system: ${ID:-$(uname -s)}; there are scripts for Ubuntu, Debian, Fedora, openSUSE and FreeBSD" >&2
	exit 1
fi
echo "System: ${PRETTY_NAME:-$ID} -> install_$platform.sh"
exec sh "$here/install_$platform.sh" "$@"
