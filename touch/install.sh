#!/usr/bin/env bash
# Builds and installs the touch screen gestures helper (three and four
# fingers) → ~/.local/lib/someshell/someshell-touch. The shell starts it when
# it is there and the machine has a touch screen. It reads /dev/input and
# writes /dev/uinput, like the on-screen keys (group input).
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
libdir=$HOME/.local/lib/someshell

command -v cargo >/dev/null || { echo "cargo is missing (pacman -S rust)" >&2; exit 1; }

cargo build --release --quiet --manifest-path "$here/Cargo.toml"
mkdir -p "$libdir"
# A new file, not the old one's bytes: it may be running
rm -f "$libdir/someshell-touch"
install -m 755 "$here/target/release/someshell-touch" "$libdir/someshell-touch"
echo ":: installed $libdir/someshell-touch (restart the shell to start it)"
