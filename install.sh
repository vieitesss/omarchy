#!/usr/bin/env bash

set -uo pipefail

if ! repo_root=$(CDPATH='' cd "$(dirname "$0")" && pwd -P); then
    echo "ERROR: could not resolve repo root" >&2
    exit 1
fi

manifest="$repo_root/manifest"
: "${HOME:?HOME is not set}"
backups_root="${XDG_STATE_HOME:-$HOME/.local/state}/omarchy-config/backups"

had_error=0
backup_dir=

if [ ! -f "$manifest" ]; then
    echo "ERROR: manifest not found: $manifest" >&2
    exit 1
fi

trim() {
    printf '%s' "$1" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//'
}

expand_destination() {
    case "$1" in
        '~')
            printf '%s\n' "$HOME"
            ;;
        '~/'*)
            printf '%s\n' "$HOME/${1#\~/}"
            ;;
        *)
            printf '%s\n' "$1"
            ;;
    esac
}

relative_to_home() {
    local path=$1
    case "$path" in
        "$HOME")
            printf '%s\n' "."
            ;;
        "$HOME"/*)
            printf '%s\n' "${path#"$HOME"/}"
            ;;
        *)
            printf '%s\n' "${path#/}"
            ;;
    esac
}

ensure_backup_dir() {
    [ -n "$backup_dir" ] && return 0

    if ! mkdir -p "$backups_root"; then
        return 1
    fi

    local stamp candidate suffix
    stamp=$(date +%Y%m%d-%H%M%S) || return 1
    candidate="$backups_root/$stamp"
    suffix=1
    while [ -e "$candidate" ] || [ -L "$candidate" ]; do
        candidate="$backups_root/$stamp-$suffix"
        suffix=$((suffix + 1))
    done

    if ! mkdir "$candidate"; then
        return 1
    fi
    backup_dir=$candidate
}

same_content() {
    local source_path=$1
    local dest_path=$2

    if [ -d "$source_path" ] && [ ! -L "$source_path" ]; then
        [ -d "$dest_path" ] && [ ! -L "$dest_path" ] || return 1
        diff -rq -- "$source_path" "$dest_path" >/dev/null 2>&1
    elif [ -f "$source_path" ] && [ ! -L "$source_path" ]; then
        [ -f "$dest_path" ] && [ ! -L "$dest_path" ] || return 1
        cmp -s -- "$source_path" "$dest_path"
    else
        return 1
    fi
}

backup_and_link() {
    local source_path=$1
    local dest_path=$2

    if ! ensure_backup_dir; then
        echo "ERROR: could not create backup directory under $backups_root" >&2
        return 1
    fi

    local relative_path backup_path
    relative_path=$(relative_to_home "$dest_path")
    backup_path="$backup_dir/$relative_path"

    if ! mkdir -p "$(dirname "$backup_path")"; then
        echo "ERROR: could not create backup directory for $dest_path" >&2
        return 1
    fi

    if ! mv -- "$dest_path" "$backup_path"; then
        echo "ERROR: could not move $dest_path to $backup_path" >&2
        return 1
    fi

    if ! ln -s -- "$source_path" "$dest_path"; then
        echo "ERROR: could not link $dest_path; restoring original" >&2
        if mv -- "$backup_path" "$dest_path"; then
            echo "RESTORED: $dest_path" >&2
        else
            echo "ERROR: could not restore $dest_path from $backup_path" >&2
        fi
        return 1
    fi

    echo "BACKUP: $dest_path -> $backup_path"
    echo "LINK: $dest_path -> $source_path"
    return 0
}

while IFS= read -r raw_line || [ -n "$raw_line" ]; do
    line=$(trim "$raw_line")

    case "$line" in
        ''|'#'*)
            continue
            ;;
    esac

    case "$line" in
        *'|'*) ;;
        *)
            echo "ERROR: invalid manifest line: $raw_line" >&2
            had_error=1
            continue
            ;;
    esac

    source_entry=$(trim "${line%%|*}")
    dest_entry=$(trim "${line#*|}")

    if [ -z "$source_entry" ] || [ -z "$dest_entry" ]; then
        echo "ERROR: invalid manifest line: $raw_line" >&2
        had_error=1
        continue
    fi

    source_path="$repo_root/$source_entry"
    dest_path=$(expand_destination "$dest_entry")

    if [ ! -e "$source_path" ]; then
        echo "MISSING: source $source_entry is not in $repo_root" >&2
        had_error=1
        continue
    fi

    if [ -L "$dest_path" ]; then
        current_target=$(readlink "$dest_path")
        if [ "$current_target" = "$source_path" ]; then
            echo "OK: $dest_path already links to $source_path"
        else
            echo "CONFLICT: $dest_path links to $current_target, not $source_path; left untouched" >&2
            had_error=1
        fi
    elif [ -e "$dest_path" ]; then
        if same_content "$source_path" "$dest_path"; then
            backup_and_link "$source_path" "$dest_path" || had_error=1
        else
            echo "CONFLICT: $dest_path exists with different content than $source_path; left untouched" >&2
            had_error=1
        fi
    else
        if mkdir -p "$(dirname "$dest_path")" && ln -s -- "$source_path" "$dest_path"; then
            echo "LINK: $dest_path -> $source_path"
        else
            echo "ERROR: could not link $dest_path -> $source_path" >&2
            had_error=1
        fi
    fi
done < "$manifest"

if [ "$had_error" -ne 0 ]; then
    echo "Finished with errors." >&2
    exit 1
fi

echo "Done."
