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
# battery. Changing it can hang or fail. Asking for it can hang with the answer
# already taken. "hang" can name one thing of each at once.
cat > "$work_root/bin/omarchy-battery-limit" <<'FAKE'
#!/bin/bash
echo "$*" >> "$FAKE_DIR/limit-calls"
hangs() { [[ " $(cat "$FAKE_DIR/hang") " = *" $1 "* ]]; }
case "$*" in
    status)
        answer=$(cat "$FAKE_DIR/limit")
        if hangs status; then echo yes > "$FAKE_DIR/hung"; fi
        while hangs status; do sleep 0.01; done
        printf '%s' "$answer" ;;
    once | on)
        trap '' TERM
        if hangs limit; then echo yes > "$FAKE_DIR/hung"; fi
        while hangs limit; do sleep 0.01; done
        ! hangs limit-fails || exit 1
        printf '%s' "$*" > "$FAKE_DIR/limit" ;;
    *) exit 2 ;;
esac
FAKE
chmod +x "$work_root/bin/busctl" "$work_root/bin/omarchy-battery-limit"
touch "$work_root/fake/hang"

# Bash calls this for a command that is not on PATH, which here is any that the
# plugin's scripts do not need. It notes the ones that a script hides or ignores too.
command_not_found_handle() {
    echo "unexpected command: $*" >> "$FAKE_DIR/unexpected"
    return 127
}
export -f command_not_found_handle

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

# Only the user's press of the panel's button may change charging. The driver
# pressed it exactly these times, and opened, moved, refreshed and restarted
# everything else.
presses="once on once once once on once once on on once once"
changes=$(grep -vx status "$work_root/fake/limit-calls" | paste -sd ' ')
if [ "$changes" = "$presses" ]; then
    echo "ok - the charge limit changes once for each press, and never without one"
else
    printf 'not ok - the charge limit changes once for each press, and never without one\n  it ran:   %s\n  expected: %s\n' "$changes" "$presses"
    failed=1
fi
# No file has another way to, even one the driver does not reach. These are all
# the lines, comments aside, that start a process or load what can (imports,
# scripts, paths of programs), that press the button or lead to it, or that name
# a charge setting. Read a new line here before adding it: only the button's
# click and its key may change charging.
# What the scripts run besides is held to the commands on the test's PATH, above.
plugin="$repo_root/omarchy/plugins/vieitesss.battery"
starts='^[[:space:]]*import\>|Process|\<running\>|[Cc]ommand|[Ee]xec|[Dd]etached|\<run\(|openUrl|create(Qml|Component)|FileView|setText|Socket|\.sh\>|\<bounded\(|\<eval\>|\<system\(|/(usr|bin|sbin|opt|sys|proc|home)\>'
presses_it='[Cc]lick|[Pp]ressed|[Aa]ctivate|changeLimit|\<changer\>|limitButton|"limit"'
settings='battery[^[:alnum:]]+limit|busctl|ChargeThreshold|charge_(control|types|behaviour)'
allowed=$(sort <<'LINES'
BarWidget.qml:import qs.Commons
BarWidget.qml:import qs.Commons as Commons
BarWidget.qml:import qs.Ui
BarWidget.qml:import QtQuick
BarWidget.qml:onPressed: root.opened = !root.opened
BarWidget.qml:running: root.service === null && root.bar !== null
HistoryChart.qml:import "Charts.js" as Charts
HistoryChart.qml:import qs.Commons
HistoryChart.qml:import qs.Commons as Commons
HistoryChart.qml:import QtQuick
History.qml:if (reader.busy) reader.running = false
History.qml:import "Charts.js" as Charts
History.qml:import QtQuick
History.qml:import Quickshell
History.qml:import Quickshell.Io
History.qml:Process {
History.qml:reader.command = ["timeout", "-s", "KILL", String(timeLimit), Qt.resolvedUrl("thin.sh").toString().replace(/^file:\/\//, ""),
History.qml:reader.running = true
History.qml:running: root.active
PanelContent.qml:const stops = [limitOffered ? "limit" : "", "range", charted ? "charts" : ""].filter(stop => stop !== "")
PanelContent.qml:else if (cursor === "limit") {
PanelContent.qml:hasCursor: root.cursor === "limit"
PanelContent.qml:id: limitButton
PanelContent.qml:implicitHeight: Math.max(title.implicitHeight, limitButton.implicitHeight)
PanelContent.qml:import "Charts.js" as Charts
PanelContent.qml:import qs.Commons
PanelContent.qml:import qs.Commons as Commons
PanelContent.qml:import qs.Ui
PanelContent.qml:import QtQuick
PanelContent.qml:objectName: "limitButton"
PanelContent.qml:onActivateRequested: {
PanelContent.qml:onClicked: root.service.changeLimit()
PanelContent.qml:onLimitOfferedChanged: if (!limitOffered && cursor === "limit") moveTo("range")
PanelContent.qml:service.changeLimit()
read.sh:busctl --system --json=short get-property "$upower" /org/freedesktop/UPower "$upower" OnBattery
read.sh:busctl --system --json=short get-property "$upower" /org/freedesktop/UPower/devices/battery_BAT0 "$upower.Device" \
read.sh:limit=$(omarchy-battery-limit status)
read.sh:#!/usr/bin/env bash
record.sh:#!/usr/bin/env bash
Service.qml:change = "command"
Service.qml:changer.command = bounded(["omarchy-battery-limit", nextLimit], changeTimeLimit)
Service.qml:changer.running = true
Service.qml:command: root.bounded([root.script("read.sh")])
Service.qml:.concat(bounded([script("record.sh"), stateDir + "/history", sample.map(shortest).join(",")]))
Service.qml:function bounded(command, seconds) { return ["timeout", "-s", "KILL", String(seconds || timeLimit)].concat(command) }
Service.qml:function busy() { return reader.running || refreshQueued }
Service.qml:function changeLimit() {
Service.qml:function recording() { return recorder.running }
Service.qml:id: changer
Service.qml:if (recorder.running) {
Service.qml:if (!refreshQueued) reader.running = true
Service.qml:import QtQuick
Service.qml:import Quickshell
Service.qml:import Quickshell.Io
Service.qml:import Quickshell.Services.UPower
Service.qml:Process {
Service.qml:Process {
Service.qml:Process {
Service.qml:recorder.command = ["flock", "-w", String(timeLimit * 1.5), Quickshell.env("XDG_RUNTIME_DIR") + "/vieitesss.battery.history.lock"]
Service.qml:recorder.running = true
Service.qml:refreshQueued = reader.running
Service.qml:running: true
thin.sh:exec {fd}< <(each_sample "$month" "$total_slots")
thin.sh:#!/usr/bin/env bash
LINES
)
found=$(cd "$plugin" && grep -rE "$starts|$presses_it|$settings" . \
    | sed 's/^\.\///; s/:[[:space:]]*/:/' | grep -vE '^[^:]*:(//|#[^!])' | sort)
if [ "$found" = "$allowed" ]; then
    echo "ok - no file of the plugin can change a charge setting without a press"
else
    echo "not ok - no file of the plugin can change a charge setting without a press"
    diff <(printf '%s\n' "$allowed") <(printf '%s\n' "$found")
    failed=1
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
