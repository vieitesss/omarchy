#!/usr/bin/env bash
set -uo pipefail

repo_root=$(CDPATH='' cd "$(dirname "$0")/.." && pwd -P)
work_root=$(mktemp -d "${TMPDIR:-/tmp}/omarchy-relink-test.XXXXXX") || exit 1
watch_pid=
trap '[ -z "$watch_pid" ] || kill "$watch_pid" 2>/dev/null; rm -rf "$work_root"' EXIT

failed=0
check() {
    local description=$1
    shift
    if "$@"; then
        printf 'ok - %s\n' "$description"
    else
        printf 'not ok - %s\n' "$description" >&2
        failed=1
    fi
}

# A copy of the repo, so the test can save files in it.
fixture="$work_root/repo"
source_dir="$fixture/omarchy/plugins/vieitesss.battery"
mkdir -p "$fixture/dev" "$fixture/omarchy/plugins"
cp -- "$repo_root/dev/relink-plugin.sh" "$fixture/dev/"
cp -r -- "$repo_root/omarchy/plugins/vieitesss.battery" "$source_dir"

relink_once() { HOME="$home" bash "$fixture/dev/relink-plugin.sh" --once "$@" >/dev/null 2>&1; }
refuses() { ! relink_once "$@"; }
new_home() {
    home="$work_root/$1"
    link="$home/.config/omarchy/plugins/vieitesss.battery"
    mkdir -p "$(dirname "$link")"
}
links_to() { [ -L "$link" ] && [ "$(readlink "$link")" = "$1" ]; }

new_home missing
check "creates a missing link" relink_once
check "the link points at the plugin" links_to "$source_dir"

new_home directory
mkdir "$link"
echo keep > "$link/file"
check "refuses a real directory" refuses
check "the directory keeps its content" grep -qx keep "$link/file"

new_home file
echo keep > "$link"
check "refuses a plain file" refuses
check "the file keeps its content" grep -qx keep "$link"

new_home elsewhere
mkdir "$work_root/other"
ln -s "$work_root/other" "$link"
check "refuses a link outside the repo" refuses
check "the outside link is untouched" links_to "$work_root/other"

new_home sibling
mkdir "$fixture-copy"
ln -s "$fixture-copy" "$link"
check "refuses a link to a folder that only shares the repo's name prefix" refuses

new_home escape
ln -s "$fixture/../other" "$link"
check "refuses a link that leaves the repo through .." refuses

new_home names
check "refuses a path as the plugin id" refuses ../plugins/vieitesss.battery
check "refuses an unknown plugin" refuses vieitesss.nothing

new_home watch
HOME="$home" bash "$fixture/dev/relink-plugin.sh" > "$work_root/watch.log" 2>&1 &
watch_pid=$!
relinked() { grep -c '^LINK:' "$work_root/watch.log" 2>/dev/null || true; }
# Saves until the running watcher answers, since it takes a moment to start watching.
relinks_on_save() {
    local before=$1 deadline=$((SECONDS + 10))
    while [ "$SECONDS" -lt "$deadline" ]; do
        echo "// saved" >> "$source_dir/HoldRule.js"
        for _ in 1 2 3 4 5; do
            [ "$(relinked)" -gt "$before" ] && return 0
            sleep 0.1
        done
    done
    cat "$work_root/watch.log" >&2
    return 1
}
check "relinks on save" relinks_on_save 1
check "the relinked link points at the plugin" links_to "$source_dir"
check "relinks on the next save" relinks_on_save "$(relinked)"

[ "$failed" -eq 0 ] && echo "relink tests passed"
exit "$failed"
