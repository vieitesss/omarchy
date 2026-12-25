#!/usr/bin/env bash
# Tests the battery plugin without the system bus: the bus address leads
# nowhere and every command the plugin runs is a fake found first on PATH.
set -uo pipefail

repo_root=$(CDPATH='' cd "$(dirname "$0")/.." && pwd -P)
work_root=$(mktemp -d "${TMPDIR:-/tmp}/omarchy-battery-test.XXXXXX") || exit 1
trap 'rm -rf "$work_root"' EXIT
failed=0

QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner \
    -input "$repo_root/tests/battery/tst_hold_rule.qml" || failed=1

mkdir -p "$work_root/bin" "$work_root/config" "$work_root/home" "$work_root/run" "$work_root/fake"
chmod 700 "$work_root/run"
cp -- "$repo_root/tests/battery/driver.qml" "$work_root/config/shell.qml"
# What BarWidget.qml imports as qs.Commons and qs.Ui, with a panel that needs no compositor.
mkdir "$work_root/config/Ui"
ln -s /usr/share/omarchy/shell/Commons "$work_root/config/"
ln -s /usr/share/omarchy/shell/Ui/* "$work_root/config/Ui/"
ln -sf "$repo_root/tests/battery/ui/KeyboardPanel.qml" "$work_root/config/Ui/"

# Answers the plugin's two property reads: the battery's seven, then the charger.
cat > "$work_root/bin/busctl" <<'FAKE'
#!/bin/bash
if [ "$(cat "$FAKE_DIR/hang")" = read ]; then trap '' TERM; sleep 20; fi
case "$*" in
    *" get-property "*OnBattery) tail -n 1 "$FAKE_DIR/reading" ;;
    *" get-property "*) head -n 7 "$FAKE_DIR/reading" ;;
    *) echo "unexpected busctl call: $*" >> "$FAKE_DIR/unexpected"; exit 1 ;;
esac
FAKE

# Stands in for Omarchy's charge limit command, which would switch the real battery.
cat > "$work_root/bin/omarchy-battery-limit" <<'FAKE'
#!/bin/bash
case "$*" in
    status) cat "$FAKE_DIR/limit" ;;
    on|off)
        echo "$1" >> "$FAKE_DIR/calls"
        # A hang that ignores a polite stop, and a slow call whose change lands
        # from a child process, as the real command's does.
        if [ "$(cat "$FAKE_DIR/hang")" = "$1" ]; then trap '' TERM; sleep 20; fi
        if [ "$(cat "$FAKE_DIR/slow")" = "$1" ]; then
            bash -c 'until [ ! -s "$FAKE_DIR/slow" ]; do sleep 0.01; done; printf "%s" "$1" > "$FAKE_DIR/limit"; echo "$1" > "$FAKE_DIR/landed"' _ "$1"
            exit
        fi
        [ ! -s "$FAKE_DIR/fail" ] || exit 1
        printf '%s' "$1" > "$FAKE_DIR/limit"
        ;;
    *) echo "unexpected omarchy-battery-limit call: $*" >> "$FAKE_DIR/unexpected"; exit 2 ;;
esac
FAKE
chmod +x "$work_root/bin/busctl" "$work_root/bin/omarchy-battery-limit"
touch "$work_root/fake/hang" "$work_root/fake/slow"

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

# The driver makes one save fail on purpose; any other warning from the plugin counts.
if ! grep -q 'driver finished' <<< "$output" || grep -q 'not ok - ' <<< "$output" \
    || grep -F "$repo_root" <<< "$output" | grep -v 'Write of .*/hold failed' | grep -qE 'WARN|ERROR'; then
    printf '%s\n' "$output" >&2
    failed=1
fi
if [ -e "$work_root/fake/unexpected" ]; then
    cat "$work_root/fake/unexpected" >&2
    failed=1
fi

[ "$failed" -eq 0 ] && echo "battery tests passed"
exit "$failed"
