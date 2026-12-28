#!/usr/bin/env bash
# Tests the recado plugin against a fake recado: no real shell or recado is
# needed. Give a folder to also save pictures of the bar widget and the panel
# there, in every scenario and both themes; that needs ImageMagick.
set -uo pipefail

repo_root=$(CDPATH='' cd "$(dirname "$0")/.." && pwd -P)
work_root=$(mktemp -d "${TMPDIR:-/tmp}/omarchy-recado-test.XXXXXX") || exit 1
hypr_pid=
cleanup() {
    if [ -n "$hypr_pid" ]; then
        kill "$hypr_pid" 2>/dev/null || true
        wait "$hypr_pid" 2>/dev/null || true
    fi
    rm -rf "$work_root"
}
trap cleanup EXIT
failed=0

mkdir -p "$work_root/bin" "$work_root/nobin" "$work_root/config" "$work_root/home-main" \
    "$work_root/home-missing" "$work_root/home-local" "$work_root/run" \
    "$work_root/fake-hypr"
hypr_responses="$work_root/fake-hypr/responses.json"
chmod 700 "$work_root/run"
cp -- "$repo_root/tests/recado/driver.qml" "$work_root/config/shell.qml"
ln -s /usr/share/omarchy/shell/Commons "$work_root/config/Commons"
mkdir "$work_root/config/Ui"
ln -s /usr/share/omarchy/shell/Ui/* "$work_root/config/Ui/"
ln -sf "$repo_root/tests/recado/ui/KeyboardPanel.qml" "$work_root/config/Ui/"

# Prints sample stream lines from the fake directory. The mode says how this
# stream behaves; normal mode reprints the snapshot whenever the file changes
# and records the lines written to its stdin. It ignores TERM so the plugin has
# to kill a stopped stream.
cat > "$work_root/recado" <<'FAKE'
#!/bin/bash
trap '' TERM
fake=${FAKE_DIR:?}
if [ "$1" = "focus" ]; then
    printf 'run' >> "$fake/focuses"
    for arg in "$@"; do printf '|%s' "$arg" >> "$fake/focuses"; done
    printf '\n' >> "$fake/focuses"
    echo "$$" >> "$fake/focus-pids"
    address=${!#}
    if [ -s "$fake/focus-mode" ]; then fmode=$(<"$fake/focus-mode"); else fmode=ok; fi
    case "$fmode" in
        ok)
            printf 'focused %s\n' "$address"
            exit 0 ;;
        gone)
            printf 'recado: agent %s is gone\n' "$address" >&2
            exit 1 ;;
        remote)
            printf 'recado: agent %s is on Machine rpi; recado cannot show agents of other Machines yet\n' "$address" >&2
            exit 1 ;;
        multiline)
            printf 'recado: first line\nsecond line\n' >&2
            exit 1 ;;
        long)
            printf 'recado: %0300d\n' 0 >&2
            exit 1 ;;
        empty)
            exit 1 ;;
        slow)
            while :; do sleep 0.05; done ;;
        tree)
            sleep 30 &
            echo "$!" >> "$fake/focus-children"
            while :; do sleep 0.05; done ;;
        late)
            sleep 0.3
            printf 'focused %s\n' "$address"
            exit 0 ;;
        *)
            exit 1 ;;
    esac
fi
printf '%s %s %s\n' "$EPOCHREALTIME" "$$" "$*" >> "$fake/starts"
echo "$$" >> "$fake/pids"
mode=$(<"$fake/mode")
print_snapshot() {
    if [ -s "$fake/snapshot" ]; then printf '%s\n' "$(<"$fake/snapshot")"; fi
}
case "$mode" in
    silent)
        while :; do sleep 0.05; done ;;
    old)
        exit 2 ;;
    ends)
        exit 0 ;;
    garbage)
        printf 'not a snapshot\n'
        while :; do sleep 0.05; done ;;
    snapshot-garbage)
        print_snapshot
        sleep 0.1
        printf 'not a snapshot\n'
        while :; do sleep 0.05; done ;;
    snapshot-exit)
        print_snapshot
        sleep 0.1
        exit 0 ;;
    oversize)
        printf '%s\n' "$(<"$fake/oversize")" ;;
esac
last=""
partial=""
while :; do
    if [ -s "$fake/snapshot" ]; then
        cur=$(<"$fake/snapshot")
        if [[ $cur != "$last" ]]; then
            printf '%s\n' "$cur"
            last=$cur
        fi
    fi
    if IFS= read -r -t 0.02 line; then
        printf '%s%s\n' "$partial" "$line" >> "$fake/input"
        partial=""
    elif [ -n "$line" ]; then
        partial+="$line"
    else
        sleep 0.02
    fi
done
FAKE
chmod +x "$work_root/recado"
cp -- "$work_root/recado" "$work_root/bin/recado"

# Stands in for wl-copy, recording every argument. It never touches a real
# clipboard.
cat > "$work_root/fake-wl-copy" <<'FAKE'
#!/bin/bash
fake=${FAKE_DIR:?}
printf 'call\n' >> "$fake/copy-calls"
printf '%s\n' "$$" >> "$fake/copy-pids"
{
    printf '%s\n' "$#"
    for arg in "$@"; do printf '%s\n' "$arg"; done
} > "$fake/copy-args"
mode=ok
if [ -s "$fake/copy-mode" ]; then mode=$(<"$fake/copy-mode"); fi
if [ "$mode" = "fail" ]; then
    exit 1
fi
if [ "$mode" = "hang" ]; then
    exec sleep 30
fi
if [ "$mode" = "race" ] && [ ! -e "$fake/copy-race" ]; then
    : > "$fake/copy-race"
    sleep 0.3
fi
if [ "$mode" = "detach" ]; then
    sleep 5 </dev/null >/dev/null 2>&1 &
    printf '%s\n' "$!" >> "$fake/copy-children"
    printf '%s' "${!#}" > "$fake/copied"
    exit 0
fi
printf '%s' "${!#}" > "$fake/copied"
exit 0
FAKE
chmod +x "$work_root/fake-wl-copy"

# Stands in for omarchy-notification-send, recording every argument. It never
# sends a real notification.
cat > "$work_root/fake-notify" <<'FAKE'
#!/bin/bash
fake=${FAKE_DIR:?}
printf 'call\n' >> "$fake/notify-calls"
printf '%s\n' "$$" >> "$fake/notify-pids"
{
    printf '%s\n' "$#"
    for arg in "$@"; do printf '%s\n' "$arg"; done
} > "$fake/notify-args"
mode=ok
if [ -s "$fake/notify-mode" ]; then mode=$(<"$fake/notify-mode"); fi
if [ "$mode" = "fail" ]; then
    exit 1
fi
if [ "$mode" = "hang" ]; then
    trap '' TERM
    exec sleep 30
fi
print_id=0
replace=""
args=("$@")
for ((i = 0; i < ${#args[@]}; i++)); do
    case ${args[i]} in
        -p|--print-id) print_id=1 ;;
        -r|--replace-id) i=$((i + 1)); replace=${args[i]} ;;
        --replace-id=*) replace=${args[i]#*=} ;;
    esac
done
if [ -n "$replace" ]; then
    printf '%s\n' "$replace"
elif (( print_id )); then
    printf '41\n'
fi
exit 0
FAKE
chmod +x "$work_root/fake-notify"
mkdir -p "$work_root/home-local/.local/bin"
cp -- "$work_root/recado" "$work_root/home-local/.local/bin/recado"

# The plugin finds only the tools the shell's command and the fake need.
for dir in "$work_root/bin" "$work_root/nobin"; do
    for tool in bash cat chmod env head ln mkdir rm sleep timeout quickshell; do
        ln -s "$(type -P "$tool")" "$dir/$tool"
    done
done

run_driver() {
    local scenario=$1 home=$2 path=$3 fake=$4 language_file=${5:-} hypr_sig=${6:-}
    local env_args=(env -u WAYLAND_DISPLAY -u XDG_STATE_HOME -u HYPRLAND_INSTANCE_SIGNATURE LC_NUMERIC=C)
    if [ -n "$hypr_sig" ]; then env_args+=("HYPRLAND_INSTANCE_SIGNATURE=$hypr_sig"); fi
    env_args+=(HOME="$home" XDG_RUNTIME_DIR="$work_root/run"
        PATH="$path" FAKE_DIR="$fake" FAKE_COPY="$work_root/fake-wl-copy"
        FAKE_NOTIFY="$work_root/fake-notify"
        PLUGIN_DIR="$repo_root/omarchy/plugins/vieitesss.recado"
        FAKE_HYPR_FILE="$hypr_responses"
        OMARCHY_LANGUAGE_FILE="$language_file" RECADO_SCENARIO="$scenario"
        QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software)
    mkdir -p "$fake"
    head -c 1048600 /dev/zero | tr '\0' x > "$fake/oversize"
    "${env_args[@]}" timeout 90 quickshell -p "$work_root/config" --no-color 2>&1
}

run_case() {
    local scenario=$1 home=$2 path=$3 fake=$4 language_file=${5:-} hypr_sig=${6:-} output
    output=$(run_driver "$scenario" "$home" "$path" "$fake" "$language_file" "$hypr_sig")
    printf '%s\n' "$output" | sed -n 's/^.*qml: \(\(not \)\{0,1\}ok - .*\)$/\1/p'
    if ! grep -q 'driver finished' <<< "$output" || grep -q 'not ok - ' <<< "$output" \
        || grep -F "$repo_root/omarchy/plugins/vieitesss.recado" <<< "$output" | grep -qE 'WARN|ERROR'; then
        printf '%s\n' "$output" >&2
        failed=1
    fi
    return 0
}

printf 'ar\n' > "$work_root/lang-ar"
printf 'es\n' > "$work_root/lang-es"
run_case main "$work_root/home-main" "$work_root/bin" "$work_root/fake-main"
run_case panel "$work_root/home-main" "$work_root/bin" "$work_root/fake-panel"
run_case brex "$work_root/home-main" "$work_root/bin" "$work_root/fake-brex"
run_case jumpmulti "$work_root/home-main" "$work_root/bin" "$work_root/fake-jumpmulti"
run_case panelfailure "$work_root/home-main" "$work_root/bin" "$work_root/fake-panelfailure"
run_case copy "$work_root/home-main" "$work_root/bin" "$work_root/fake-copycase"
run_case copyrace "$work_root/home-main" "$work_root/bin" "$work_root/fake-copyrace"
run_case copytimeout "$work_root/home-main" "$work_root/bin" "$work_root/fake-copytimeout"
run_case notifytimeout "$work_root/home-main" "$work_root/bin" "$work_root/fake-notifytimeout"
run_case notifydestroy "$work_root/home-main" "$work_root/bin" "$work_root/fake-notifydestroy"
run_case copyclose "$work_root/home-main" "$work_root/bin" "$work_root/fake-copyclose"
run_case copydetach "$work_root/home-main" "$work_root/bin" "$work_root/fake-copydetach"
run_case copyupstream "$work_root/home-main" "$work_root/bin" "$work_root/fake-copyupstream"
run_case copyisolate "$work_root/home-main" "$work_root/bin" "$work_root/fake-copyisolate"
printf '%s\n' '{"clients":[{"address":"0xbeef","class":"brex","focusHistoryID":0},{"address":"0xcafe","class":"brex","focusHistoryID":2}],"monitors":[],"workspaces":[],"activewindow":{}}' > "$hypr_responses"
python3 "$repo_root/tests/recado/fake-hyprland.py" "$work_root/run/hypr/probe" "$hypr_responses" \
    > "$work_root/fake-hypr/server.out" 2>&1 &
hypr_pid=$!
for _ in $(seq 1 200); do
    [ -S "$work_root/run/hypr/probe/.socket.sock" ] \
        && [ -S "$work_root/run/hypr/probe/.socket2.sock" ] && break
    sleep 0.01
done
run_case hypr "$work_root/home-main" "$work_root/bin" "$work_root/fake-hyprdata" "" probe
kill "$hypr_pid" 2>/dev/null || true
wait "$hypr_pid" 2>/dev/null || true
hypr_pid=
run_case jumpstop "$work_root/home-main" "$work_root/bin" "$work_root/fake-jumpstop"
run_case jumpcancel "$work_root/home-main" "$work_root/bin" "$work_root/fake-jumpcancel"
run_case jump "$work_root/home-main" "$work_root/bin" "$work_root/fake-jump"
run_case jumpmissing "$work_root/home-missing" "$work_root/nobin" "$work_root/fake-jumpmissing"
run_case spanish "$work_root/home-main" "$work_root/bin" "$work_root/fake-spanish" "$work_root/lang-es"
run_case mirror "$work_root/home-main" "$work_root/bin" "$work_root/fake-mirror" "$work_root/lang-ar"
run_case localbin "$work_root/home-local" "$work_root/nobin" "$work_root/fake-local"
run_case missing "$work_root/home-missing" "$work_root/nobin" "$work_root/fake-missing"

# Every stream process the fake started, including the one left up when the
# driver exited, must be gone once the shell has ended.
alive() {
    local pid=$1
    [ -d "/proc/$pid" ] || return 1
    local stat
    read -r stat < "/proc/$pid/stat" 2>/dev/null || return 1
    stat=${stat##*) }
    [ "${stat%% *}" != Z ]
}

left=0
if [ -f "$work_root/fake-main/pids" ]; then
    while IFS= read -r pid; do
        [ -n "$pid" ] || continue
        deadline=$((SECONDS + 3))
        while alive "$pid" && [ "$SECONDS" -lt "$deadline" ]; do sleep 0.05; done
        if alive "$pid"; then
            echo "not ok - a stream process is still running after the shell ended: $pid"
            left=1
        fi
    done < "$work_root/fake-main/pids"
fi
if [ "$left" -eq 0 ]; then
    echo "ok - no stream process is left running after the shell ends"
else
    failed=1
fi

# Omarchy's default font. Other Nerd Fonts, from version 3, have the same glyphs.
glyphs=$(grep -oP '[\x{F0000}-\x{FFFFD}]' "$repo_root/omarchy/plugins/vieitesss.recado/BarWidget.qml" | sort -u)
missing=$(while read -r glyph; do
    [ -n "$glyph" ] || continue
    code=$(printf '%x' "'$glyph")
    fc-list ":family=JetBrainsMono Nerd Font:charset=$code" family | grep -q . || echo "$code"
done <<< "$glyphs")
if [ -n "$glyphs" ] && [ -z "$missing" ]; then
    echo "ok - every glyph of the bar widget is in JetBrainsMono Nerd Font"
else
    printf 'not ok - every glyph of the bar widget is in JetBrainsMono Nerd Font\n  missing: %s\n' "$missing"
    failed=1
fi

en_keys=$(grep -o '^  "[^"]*"' "$repo_root/omarchy/plugins/vieitesss.recado/i18n/en.json")
es_keys=$(grep -o '^  "[^"]*"' "$repo_root/omarchy/plugins/vieitesss.recado/i18n/es.json")
if [ -n "$en_keys" ] && [ "$en_keys" = "$es_keys" ]; then
    echo "ok - both languages have the same texts"
else
    echo "not ok - both languages have the same texts"
    failed=1
fi

if grep -Fq 'Before the first snapshot the icon shows alone, with `Connecting` in its' \
        "$repo_root/README.md" \
    && grep -Fq 'The `?` is only for a stream that fails' "$repo_root/README.md" \
    && ! grep -Fq 'Before the first snapshot the icon has a `?`' "$repo_root/README.md"; then
    echo "ok - the README says the icon shows alone until a stream fails"
else
    echo "not ok - the README says the icon shows alone until a stream fails"
    failed=1
fi

if grep -Fq "\`y\` copies the selected agent's address" "$repo_root/README.md" \
    && grep -Fq "\`Shift + y\` copies its upstream" "$repo_root/README.md" \
    && grep -Fq 'right-clicking a row selects it and copies its address' "$repo_root/README.md"; then
    echo "ok - the README describes copying addresses"
else
    echo "not ok - the README describes copying addresses"
    failed=1
fi

if grep -Fq 'o.rebind("SUPER + CTRL + A", "Recado", { panel = "vieitesss.recado" })' \
        "$repo_root/hypr/bindings.lua" \
    && grep -Fq 'o.rebind("SUPER + ALT + A", "Audio", { panel = "omarchy.audio" })' \
        "$repo_root/hypr/bindings.lua"; then
    echo "ok - Recado is on SUPER + CTRL + A and Audio moved to SUPER + ALT + A"
else
    echo "not ok - Recado is on SUPER + CTRL + A and Audio moved to SUPER + ALT + A"
    failed=1
fi

battery_line=$(grep -n '^omarchy/plugins/vieitesss\.battery|' "$repo_root/manifest" | cut -d: -f1)
recado_line=$(grep -n '^omarchy/plugins/vieitesss\.recado|~/.config/omarchy/plugins/vieitesss\.recado$' \
    "$repo_root/manifest" | cut -d: -f1)
if [ -n "$battery_line" ] && [ -n "$recado_line" ] && [ "$recado_line" -gt "$battery_line" ]; then
    echo "ok - the recado plugin is in manifest after the battery plugin"
else
    echo "not ok - the recado plugin is in manifest after the battery plugin"
    failed=1
fi

# The folder argument saves a picture of the widget in every state.
if [ $# -gt 0 ]; then
    mkdir -p "$1"
    cp -- "$repo_root/tests/recado/icons.qml" "$work_root/config/shell.qml"
    mkdir -p "$work_root/pictures"
    for theme in tokyo-night catppuccin-latte; do
        home=$(mktemp -d "$work_root/XXXXXX")
        mkdir -p "$home/.local/state/omarchy/current/theme"
        cp -- "/usr/share/omarchy/themes/$theme/colors.toml" "$home/.local/state/omarchy/current/theme/"
        env -u WAYLAND_DISPLAY -u XDG_STATE_HOME -u XDG_CONFIG_HOME LC_NUMERIC=C \
            HOME="$home" XDG_RUNTIME_DIR="$work_root/run" \
            PLUGIN_DIR="$repo_root/omarchy/plugins/vieitesss.recado" PICTURE="$work_root/pictures/$theme.png" \
            QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software \
            timeout 60 quickshell -p "$work_root/config" --no-color > "$work_root/pictures/$theme.log" 2>&1 \
            || { cat "$work_root/pictures/$theme.log" >&2; failed=1; }
    done
    if magick \( "$work_root/pictures/tokyo-night.png" "$work_root/pictures/catppuccin-latte.png" +append \) \
        "$1/recado-icons.png"; then
        echo "ok - saved $1/recado-icons.png"
    else
        echo "not ok - could not save pictures in $1"
        failed=1
    fi

    cp -- "$repo_root/tests/recado/panel.qml" "$work_root/config/shell.qml"
    mkdir -p "$work_root/panels"
    for theme in tokyo-night catppuccin-latte; do
        home=$(mktemp -d "$work_root/XXXXXX")
        mkdir -p "$home/.local/state/omarchy/current/theme" "$work_root/panels/$theme"
        cp -- "/usr/share/omarchy/themes/$theme/colors.toml" "$home/.local/state/omarchy/current/theme/"
        env -u WAYLAND_DISPLAY -u XDG_STATE_HOME -u XDG_CONFIG_HOME LC_NUMERIC=C \
            HOME="$home" XDG_RUNTIME_DIR="$work_root/run" \
            PLUGIN_DIR="$repo_root/omarchy/plugins/vieitesss.recado" \
            PICTURE_DIR="$work_root/panels/$theme" \
            QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software \
            timeout 60 quickshell -p "$work_root/config" --no-color \
            > "$work_root/panels/$theme.log" 2>&1 \
            || { cat "$work_root/panels/$theme.log" >&2; failed=1; }
    done
    for name in tree nobody unreachable failing many jumpfail copied; do
        if magick \( "$work_root/panels/tokyo-night/$name.png" \
            "$work_root/panels/catppuccin-latte/$name.png" +append \) \
            "$1/recado-panel-$name.png"; then
            echo "ok - saved $1/recado-panel-$name.png"
        else
            echo "not ok - could not save $1/recado-panel-$name.png"
            failed=1
        fi
    done
fi

[ "$failed" -eq 0 ] && echo "recado tests passed"
exit "$failed"
