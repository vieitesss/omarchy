#!/usr/bin/env bash
# Recreates a plugin's link in ~/.config on every save, because Omarchy does
# not see edits behind a link. Runs until stopped; --once relinks and exits.
# Usage: dev/relink-plugin.sh [--once] [plugin-id]
set -euo pipefail

once=0
if [ "${1:-}" = --once ]; then
    once=1
    shift
fi
plugin=${1:-vieitesss.battery}
: "${HOME:?HOME is not set}"

repo_root=$(CDPATH='' cd "$(dirname "$0")/.." && pwd -P)
source_path="$repo_root/omarchy/plugins/$plugin"
link="$HOME/.config/omarchy/plugins/$plugin"

case "$plugin" in
    */*|.*) echo "ERROR: not a plugin id: $plugin" >&2; exit 1 ;;
esac
if [ ! -f "$source_path/manifest.json" ]; then
    echo "ERROR: no plugin at $source_path" >&2
    exit 1
fi

relink() {
    if [ -L "$link" ]; then
        local target
        target=$(realpath -m -- "$link")
        case "$target" in
            "$repo_root"/*) ;;
            *)
                echo "REFUSED: $link links to $target, outside $repo_root" >&2
                return 1
                ;;
        esac
        rm -- "$link"
    elif [ -e "$link" ]; then
        echo "REFUSED: $link is not a link" >&2
        return 1
    fi
    mkdir -p -- "$(dirname "$link")"
    ln -s -- "$source_path" "$link"
    echo "LINK: $link -> $source_path"
}

relink
[ "$once" -eq 1 ] && exit 0

# Watches the parent folder, so a plugin folder that is deleted and recreated is
# still watched.
plugins_dir=$(dirname "$source_path")
exec 3< <(exec inotifywait -mqr --format '%e %w%f' \
    -e close_write,create,delete,move,delete_self,move_self -- "$plugins_dir")
trap 'kill "$!" 2>/dev/null || true' EXIT

# Saving one file fires several events; wait for a quiet moment, then relink once.
while read -r events path <&3; do
    changed=0
    while :; do
        case "$events $path" in
            *_SELF*" $plugins_dir/")
                echo "ERROR: $plugins_dir was removed" >&2
                exit 1
                ;;
            *" $source_path" | *" $source_path/"*) changed=1 ;;
        esac
        read -r -t 0.2 events path <&3 || break
    done
    if [ "$changed" -eq 1 ] && [ -f "$source_path/manifest.json" ]; then
        relink
    fi
done
echo "ERROR: inotifywait stopped" >&2
exit 1
