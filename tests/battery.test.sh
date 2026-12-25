#!/usr/bin/env bash
# Tests the battery plugin without the system bus: the bus address leads
# nowhere and every command the plugin runs is a fake found first on PATH.
# Give a folder to also save a picture of the bar widget there, in every state;
# that needs ImageMagick.
set -uo pipefail

repo_root=$(CDPATH='' cd "$(dirname "$0")/.." && pwd -P)
work_root=$(mktemp -d "${TMPDIR:-/tmp}/omarchy-battery-test.XXXXXX") || exit 1
trap 'rm -rf "$work_root"' EXIT
failed=0

mkdir -p "$work_root/bin" "$work_root/config" "$work_root/home" "$work_root/run" "$work_root/fake"
chmod 700 "$work_root/run"
cp -- "$repo_root/tests/battery/driver.qml" "$work_root/config/shell.qml"
# What BarWidget.qml imports as qs.Commons and qs.Ui, with a panel that needs no compositor.
mkdir "$work_root/config/Ui"
ln -s /usr/share/omarchy/shell/Commons "$work_root/config/"
ln -s /usr/share/omarchy/shell/Ui/* "$work_root/config/Ui/"
ln -sf "$repo_root/tests/battery/ui/KeyboardPanel.qml" "$work_root/config/Ui/"

# Answers the plugin's two property reads: the battery's eight, then the charger.
cat > "$work_root/bin/busctl" <<'FAKE'
#!/bin/bash
if [ "$(cat "$FAKE_DIR/hang")" = read ]; then trap '' TERM; echo yes > "$FAKE_DIR/hung"; sleep 20; fi
case "$*" in
    *" get-property "*OnBattery) tail -n 1 "$FAKE_DIR/reading" ;;
    *" get-property "*) head -n 8 "$FAKE_DIR/reading" ;;
    *) echo "unexpected busctl call: $*" >> "$FAKE_DIR/unexpected"; exit 1 ;;
esac
FAKE

# Stands in for Omarchy's charge limit command, which would switch the real
# battery. The plugin may only ask for the limit.
cat > "$work_root/bin/omarchy-battery-limit" <<'FAKE'
#!/bin/bash
echo "$*" >> "$FAKE_DIR/limit-calls"
[ "$*" = status ] || exit 2
cat "$FAKE_DIR/limit"
FAKE
chmod +x "$work_root/bin/busctl" "$work_root/bin/omarchy-battery-limit"
touch "$work_root/fake/hang"

# Hangs in place of the first command record.sh runs, until it is killed or let go.
cat > "$work_root/bin/mkdir" <<'FAKE'
#!/bin/bash
trap '' TERM
while [ "$(cat "$FAKE_DIR/hang")" = record ]; do sleep 0.01; done
exec /usr/bin/mkdir "$@"
FAKE
chmod +x "$work_root/bin/mkdir"

# Hangs the same way in the middle of thin.sh.
cat > "$work_root/bin/grep" <<'FAKE'
#!/bin/bash
trap '' TERM
while [ "$(cat "$FAKE_DIR/hang")" = history ]; do sleep 0.01; done
exec /usr/bin/grep "$@"
FAKE
chmod +x "$work_root/bin/grep"

# A copy of the plugin whose read.sh cannot start.
cp -r -- "$repo_root/omarchy/plugins/vieitesss.battery" "$work_root/unstartable"
chmod -x "$work_root/unstartable/read.sh"

# Only the fakes and what they need: /usr/bin holds the real charge limit command.
for tool in awk bash cat chmod cmp env flock gzip head ln quickshell rm sleep sync tail timeout truncate wc; do
    ln -s "/usr/bin/$tool" "$work_root/bin/$tool"
done
test_path="$work_root/bin"
for fake in busctl omarchy-battery-limit; do
    if [ "$(PATH="$test_path" type -P "$fake")" != "$work_root/bin/$fake" ]; then
        echo "ERROR: the fake $fake is missing; refusing to run against the real one" >&2
        exit 1
    fi
done

output=$(env -u WAYLAND_DISPLAY -u XDG_STATE_HOME \
    HOME="$work_root/home" XDG_RUNTIME_DIR="$work_root/run" \
    DBUS_SYSTEM_BUS_ADDRESS=unix:path=/nonexistent DBUS_SESSION_BUS_ADDRESS=unix:path=/nonexistent \
    PATH="$test_path" FAKE_DIR="$work_root/fake" \
    PLUGIN_DIR="$repo_root/omarchy/plugins/vieitesss.battery" UNSTARTABLE_DIR="$work_root/unstartable" \
    QT_QPA_PLATFORM=offscreen timeout 60 quickshell -p "$work_root/config" --no-color 2>&1)
printf '%s\n' "$output" | sed -n 's/^.*qml: \(\(not \)\{0,1\}ok - .*\)$/\1/p'

if ! grep -q 'driver finished' <<< "$output" || grep -q 'not ok - ' <<< "$output" \
    || grep -F "$repo_root" <<< "$output" | grep -qE 'WARN|ERROR'; then
    printf '%s\n' "$output" >&2
    failed=1
fi

# The plugin only reads: no run of the driver changed a charge setting, and no
# file has another way to, even one the driver does not reach. "omarchy battery
# limit" is the same command as omarchy-battery-limit.
limit_calls=$(sort -u "$work_root/fake/limit-calls")
if [ "$limit_calls" = status ]; then
    echo "ok - the plugin only asks omarchy-battery-limit for its status"
else
    printf 'not ok - the plugin only asks omarchy-battery-limit for its status\n  it ran: %q\n' "$limit_calls"
    failed=1
fi
if changes=$(grep -rnE 'battery[^[:alnum:]]+limit|busctl|ChargeThreshold|charge_(control|types|behaviour)' "$repo_root/omarchy/plugins/vieitesss.battery" \
    | grep -vE 'omarchy-battery-limit status\)|busctl --system --json=short get-property '); then
    printf 'not ok - no file of the plugin can change a charge setting\n%s\n' "$changes"
    failed=1
else
    echo "ok - no file of the plugin can change a charge setting"
fi
# Omarchy's default font. Other Nerd Fonts, from version 3, have the same glyphs.
glyphs=$(grep -oP '[\x{F0000}-\x{FFFFD}]' "$repo_root/omarchy/plugins/vieitesss.battery/BarWidget.qml" | sort -u)
missing=$(while read -r glyph; do
    code=$(printf '%x' "'$glyph")
    fc-list ":family=JetBrainsMono Nerd Font:charset=$code" family | grep -q . || echo "$code"
done <<< "$glyphs")
if [ -n "$glyphs" ] && [ -z "$missing" ]; then
    echo "ok - every glyph of the bar widget is in JetBrainsMono Nerd Font"
else
    printf 'not ok - every glyph of the bar widget is in JetBrainsMono Nerd Font\n  missing: %s\n' "$missing"
    failed=1
fi
if [ -e "$work_root/fake/unexpected" ]; then
    cat "$work_root/fake/unexpected" >&2
    failed=1
fi

# The top half is at bar size, and the bottom half the same pixels enlarged.
if [ $# -gt 0 ]; then
    cp -- "$repo_root/tests/battery/icons.qml" "$work_root/config/shell.qml"
    for font in "JetBrainsMono Nerd Font" "Terminess Nerd Font Mono"; do
        for theme in tokyo-night catppuccin-latte; do
            home=$(mktemp -d "$work_root/XXXXXX")
            mkdir -p "$home/.local/state/omarchy/current/theme"
            cp -- "/usr/share/omarchy/themes/$theme/colors.toml" "$home/.local/state/omarchy/current/theme/"
            env -u WAYLAND_DISPLAY -u XDG_STATE_HOME -u XDG_CONFIG_HOME HOME="$home" XDG_RUNTIME_DIR="$work_root/run" \
                DBUS_SYSTEM_BUS_ADDRESS=unix:path=/nonexistent DBUS_SESSION_BUS_ADDRESS=unix:path=/nonexistent \
                PLUGIN_DIR="$repo_root/omarchy/plugins/vieitesss.battery" FONT="$font" PICTURE="$home/small.png" \
                QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software timeout 60 quickshell -p "$work_root/config" --no-color > "$home/log" 2>&1
            magick -background gray "$home/small.png" \( +clone -filter point -resize 300% \) -append "$work_root/$theme-${font%% *}.png" || { cat "$home/log" >&2; failed=1; }
        done
    done
    magick \( "$work_root/tokyo-night-JetBrainsMono.png" "$work_root/catppuccin-latte-JetBrainsMono.png" -append \) \
        \( "$work_root/tokyo-night-Terminess.png" "$work_root/catppuccin-latte-Terminess.png" -append \) +append "$1/battery-icons.png" || failed=1
fi

[ "$failed" -eq 0 ] && echo "battery tests passed"
exit "$failed"
