#!/bin/bash
# load.sh: load the caret plugin into the running Hyprland, building it first
# when there is no build for this exact version (4 seconds, after an update).
set -euo pipefail
here=$(dirname -- "$(realpath -- "$0")")
out=${XDG_DATA_HOME:-$HOME/.local/share}/omarchy-paths
key=$({ hyprctl version; cat "$here/main.cpp"; } | sha256sum | cut -c1-16)
so=$out/caret-$key.so
if [[ ! -f $so ]]; then
  mkdir -p "$out"
  tmp=$(mktemp "$out/build.XXXXXX")
  trap 'rm -f "$tmp"' EXIT
  read -ra flags < <(pkg-config --cflags hyprland pixman-1 libdrm)
  g++ -std=c++26 -O2 -fPIC -shared -fno-gnu-unique "${flags[@]}" -o "$tmp" "$here/main.cpp"
  chmod 755 "$tmp"
  mv "$tmp" "$so"
fi
hyprctl plugin list | grep -q '^Plugin caret ' || hyprctl plugin load "$so"
