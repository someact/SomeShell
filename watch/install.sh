#!/usr/bin/env bash
# Builds and installs the text watcher of the game overlay (the Translate
# panel) → ~/.local/lib/someshell/someshell-watch. The shell starts it while
# the panel is on and its window is open. It runs tesseract to read the text.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
libdir=$HOME/.local/lib/someshell

command -v cargo >/dev/null || { echo "cargo is missing (pacman -S rust)" >&2; exit 1; }

cargo build --release --quiet --manifest-path "$here/Cargo.toml"
mkdir -p "$libdir"
# A new file, not the old one's bytes: it may be running
rm -f "$libdir/someshell-watch"
install -m 755 "$here/target/release/someshell-watch" "$libdir/someshell-watch"
echo ":: installed $libdir/someshell-watch (restart the shell to start it)"
