#!/usr/bin/env bash
set -uo pipefail

repo_root=$(CDPATH='' cd "$(dirname "$0")/.." && pwd -P)
installer="$repo_root/install.sh"
work_root=$(mktemp -d "${TMPDIR:-/tmp}/omarchy-config-links-test.XXXXXX") || exit 1
trap 'rm -rf "$work_root"' EXIT

passed=0
failed=0
output=
status=

pass() {
    passed=$((passed + 1))
    printf 'ok %d - %s\n' "$passed" "$1"
}

fail() {
    failed=$((failed + 1))
    printf 'not ok %d - %s\n' "$failed" "$1" >&2
}

run_installer() {
    local home=$1
    local state=${2:-}
    if [ -n "$state" ]; then
        output=$(HOME="$home" XDG_STATE_HOME="$state" bash "$installer" 2>&1)
    else
        output=$(unset XDG_STATE_HOME; HOME="$home" bash "$installer" 2>&1)
    fi
    status=$?
}

check_status() {
    local description=$1
    local expected=$2
    if [ "$status" -eq "$expected" ]; then
        pass "$description"
    else
        fail "$description (status $status, expected $expected; output: $output)"
    fi
}

check_output_contains() {
    local description=$1
    local needle=$2
    case "$output" in
        *"$needle"*) pass "$description" ;;
        *) fail "$description (output did not contain: $needle; output: $output)" ;;
    esac
}

check_link() {
    local description=$1
    local link=$2
    local target=$3
    if [ -L "$link" ] && [ "$(readlink "$link")" = "$target" ]; then
        pass "$description"
    else
        fail "$description (expected symlink $link -> $target)"
    fi
}

check_absent() {
    local description=$1
    local path=$2
    if [ ! -e "$path" ] && [ ! -L "$path" ]; then
        pass "$description"
    else
        fail "$description ($path exists)"
    fi
}

check_not_link() {
    local description=$1
    local path=$2
    if [ ! -L "$path" ] && [ -e "$path" ]; then
        pass "$description"
    else
        fail "$description ($path should be a non-link that exists)"
    fi
}

check_same_file() {
    local description=$1
    local first=$2
    local second=$3
    if [ -f "$first" ] && [ -f "$second" ] && cmp -s -- "$first" "$second"; then
        pass "$description"
    else
        fail "$description ($first and $second differ)"
    fi
}

check_same_tree() {
    local description=$1
    local first=$2
    local second=$3
    if [ -d "$first" ] && [ -d "$second" ] && diff -rq -- "$first" "$second" >/dev/null 2>&1; then
        pass "$description"
    else
        fail "$description ($first and $second differ)"
    fi
}

check_manifest_links() {
    local description=$1
    local home=$2
    local line source_entry dest_entry dest_path target
    while IFS= read -r line; do
        case "$line" in
            ''|'#'*) continue ;;
        esac
        source_entry=${line%%|*}
        dest_entry=${line#*|}
        dest_path="$home/${dest_entry#\~/}"
        target="$repo_root/$source_entry"
        check_link "$description $dest_entry" "$dest_path" "$target"
    done < "$repo_root/manifest"
}

# Fresh install: create parents and link every manifest entry.
home="$work_root/fresh/home"
state="$work_root/fresh/state"
mkdir -p "$home"
run_installer "$home" "$state"
check_status "fresh install exits 0" 0
check_manifest_links "fresh install links" "$home"
check_absent "fresh install creates no backup directory" "$state/omarchy-config/backups"
if [ -x "$home/.config/omarchy/hooks/theme-set.d/10-owe-sync" ]; then
    pass "fresh install keeps executable hook"
else
    fail "fresh install keeps executable hook"
fi

# Second run changes nothing; replacing a link with a plain file is repaired.
home="$work_root/rerun/home"
state="$work_root/rerun/state"
mkdir -p "$home"
run_installer "$home" "$state"
check_status "second-run test first install exits 0" 0
run_installer "$home" "$state"
check_status "second run exits 0" 0
check_output_contains "second run reports existing links" "OK:"
ok_count=$(printf '%s\n' "$output" | grep -c '^OK:')
entry_count=$(grep -cvE '^[[:space:]]*(#|$)' "$repo_root/manifest")
if [ "$ok_count" -eq "$entry_count" ]; then
    pass "second run reports every entry already linked"
else
    fail "second run reports every entry already linked ($ok_count of $entry_count)"
fi
check_absent "second run creates no backup directory" "$state/omarchy-config/backups"

dest="$home/.config/omarchy/shell.json"
rm -- "$dest"
cp -- "$repo_root/omarchy/shell.json" "$dest"
run_installer "$home" "$state"
check_status "replaced link repair exits 0" 0
check_link "replaced link is relinked" "$dest" "$repo_root/omarchy/shell.json"
backup_root="$state/omarchy-config/backups"
backup_dir=$(find "$backup_root" -mindepth 1 -maxdepth 1 -type d | head -n 1)
check_same_file "replaced link plain file is backed up" \
    "$backup_dir/.config/omarchy/shell.json" "$repo_root/omarchy/shell.json"

# Same-content file and directory are moved into one timestamped backup dir.
home="$work_root/same/home"
mkdir -p "$home/.config/omarchy/plugins"
cp -- "$repo_root/omarchy/shell.toml" "$home/.config/omarchy/shell.toml"
cp -a -- "$repo_root/omarchy/plugins/vieitesss.paths" \
    "$home/.config/omarchy/plugins/vieitesss.paths"
run_installer "$home"
check_status "same-content backup exits 0" 0
check_manifest_links "same-content backup links" "$home"
backup_root="$home/.local/state/omarchy-config/backups"
backup_dir_count=$(find "$backup_root" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')
if [ "$backup_dir_count" -eq 1 ]; then
    pass "one timestamped backup directory for the run"
else
    fail "one timestamped backup directory for the run (found $backup_dir_count)"
fi
backup_dir=$(find "$backup_root" -mindepth 1 -maxdepth 1 -type d | head -n 1)
check_same_file "same-content file kept relative path in backup" \
    "$backup_dir/.config/omarchy/shell.toml" "$repo_root/omarchy/shell.toml"
check_same_tree "same-content directory tree kept relative path in backup" \
    "$backup_dir/.config/omarchy/plugins/vieitesss.paths" \
    "$repo_root/omarchy/plugins/vieitesss.paths"

# Different content is left untouched, reported, and the rest still runs.
home="$work_root/conflict/home"
state="$work_root/conflict/state"
mkdir -p "$home/.config/omarchy/plugins"
printf 'different\n' > "$home/.config/omarchy/shell.toml"
cp -a -- "$repo_root/omarchy/plugins/vieitesss.paths" \
    "$home/.config/omarchy/plugins/vieitesss.paths"
printf 'extra\n' > "$home/.config/omarchy/plugins/vieitesss.paths/extra.txt"
run_installer "$home" "$state"
check_status "different content exits 1" 1
check_output_contains "different content is reported" "CONFLICT:"
check_not_link "different file is left untouched" "$home/.config/omarchy/shell.toml"
if [ -f "$home/.config/omarchy/shell.toml" ] && grep -qx 'different' "$home/.config/omarchy/shell.toml"; then
    pass "different file keeps its content"
else
    fail "different file keeps its content"
fi
if [ -d "$home/.config/omarchy/plugins/vieitesss.paths" ] && \
    [ ! -L "$home/.config/omarchy/plugins/vieitesss.paths" ] && \
    [ -f "$home/.config/omarchy/plugins/vieitesss.paths/extra.txt" ]; then
    pass "different directory tree is left untouched"
else
    fail "different directory tree is left untouched"
fi
check_link "different content carries on with other entries" \
    "$home/.config/hypr/autostart.lua" "$repo_root/hypr/autostart.lua"
check_absent "different content creates no backup" "$state/omarchy-config/backups"

# A link pointing somewhere else is left untouched.
home="$work_root/elsewhere/home"
state="$work_root/elsewhere/state"
mkdir -p "$home/.config/hypr" "$work_root/elsewhere"
cp -- "$repo_root/hypr/bindings.lua" "$work_root/elsewhere/same-content.lua"
ln -s "$work_root/elsewhere/same-content.lua" "$home/.config/hypr/bindings.lua"
run_installer "$home" "$state"
check_status "link elsewhere exits 1" 1
check_output_contains "link elsewhere is reported" "CONFLICT:"
check_link "link elsewhere is left untouched" \
    "$home/.config/hypr/bindings.lua" "$work_root/elsewhere/same-content.lua"
check_link "link elsewhere carries on with other entries" \
    "$home/.config/hypr/autostart.lua" "$repo_root/hypr/autostart.lua"
check_absent "link elsewhere creates no backup" "$state/omarchy-config/backups"

# Missing source is reported and causes exit 1 after other entries run.
fixture="$work_root/missing-source/repo"
mkdir -p "$fixture/src"
cp -- "$installer" "$fixture/install.sh"
printf 'present\n' > "$fixture/src/file"
{
    printf '# comment\n'
    printf '\n'
    printf 'missing/file|~/.config/missing/file\n'
    printf 'src/file|~/.config/src/file\n'
} > "$fixture/manifest"
home="$work_root/missing-source/home"
state="$work_root/missing-source/state"
mkdir -p "$home"
output=$(HOME="$home" XDG_STATE_HOME="$state" bash "$fixture/install.sh" 2>&1)
status=$?
check_status "missing source exits 1" 1
check_output_contains "missing source is reported" "MISSING:"
check_absent "missing source creates no destination" "$home/.config/missing/file"
check_link "missing source carries on with other entries" \
    "$home/.config/src/file" "$fixture/src/file"
check_absent "missing source creates no backup" "$state/omarchy-config/backups"

# A failed link after moving the original restores the original.
fixture="$work_root/restore/repo with space"
home="$work_root/restore/home"
state="$work_root/restore/state"
fakebin="$work_root/restore/bin"
mkdir -p "$fixture/src" "$home/.config/src" "$fakebin"
cp -- "$installer" "$fixture/install.sh"
printf 'source\n' > "$fixture/src/file"
printf 'src/file|~/.config/src/file\n' > "$fixture/manifest"
printf 'source\n' > "$home/.config/src/file"
printf '#!/usr/bin/env bash\nexit 1\n' > "$fakebin/ln"
chmod +x "$fakebin/ln"
output=$(HOME="$home" XDG_STATE_HOME="$state" PATH="$fakebin:$PATH" \
    bash "$fixture/install.sh" 2>&1)
status=$?
check_status "link failure after move exits 1" 1
check_not_link "link failure restores original file" "$home/.config/src/file"
check_same_file "restored original keeps its content" \
    "$home/.config/src/file" "$fixture/src/file"
backup_files=$(find "$state/omarchy-config/backups" -type f 2>/dev/null | wc -l | tr -d ' ')
if [ "$backup_files" -eq 0 ]; then
    pass "restored original is no longer in backup"
else
    fail "restored original is no longer in backup (found $backup_files)"
fi

# Paths containing spaces work for home, state, sources, and backups.
home="$work_root/space test/home with space"
state="$work_root/space test/state with space"
mkdir -p "$home/.config/omarchy"
cp -- "$repo_root/omarchy/shell.toml" "$home/.config/omarchy/shell.toml"
run_installer "$home" "$state"
check_status "path with space exits 0" 0
check_manifest_links "path with space links" "$home"
backup_root="$state/omarchy-config/backups"
backup_dir_count=$(find "$backup_root" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')
if [ "$backup_dir_count" -eq 1 ]; then
    pass "path with space creates one backup directory"
else
    fail "path with space creates one backup directory (found $backup_dir_count)"
fi
backup_dir=$(find "$backup_root" -mindepth 1 -maxdepth 1 -type d | head -n 1)
check_same_file "path with space backup keeps relative path" \
    "$backup_dir/.config/omarchy/shell.toml" "$repo_root/omarchy/shell.toml"

printf '\n%d passed, %d failed\n' "$passed" "$failed"
[ "$failed" -eq 0 ]
