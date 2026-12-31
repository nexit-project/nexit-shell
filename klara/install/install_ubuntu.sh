#!/bin/sh
# Dependencies of Klara on Ubuntu (24.04 or newer, and what is based on it). Options: --help
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/common.sh"
. "$here/apt.sh"
parse_args "$@"
install_apt
install_go
install_flutter
check_build_deps
next_steps
