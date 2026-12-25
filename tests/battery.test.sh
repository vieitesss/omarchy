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

# Answers the service's two property reads: the battery's six, then the charger.
cat > "$work_root/bin/busctl" <<'FAKE'
#!/bin/bash
case "$*" in
    *" get-property "*OnBattery) tail -n 1 "$FAKE_DIR/reading" ;;
    *" get-property "*) head -n 6 "$FAKE_DIR/reading" ;;
    *) echo "unexpected busctl call: $*" >> "$FAKE_DIR/unexpected"; exit 1 ;;
esac
FAKE
chmod +x "$work_root/bin/busctl"

output=$(env -u WAYLAND_DISPLAY -u XDG_STATE_HOME \
    HOME="$work_root/home" XDG_RUNTIME_DIR="$work_root/run" \
    DBUS_SYSTEM_BUS_ADDRESS=unix:path=/nonexistent DBUS_SESSION_BUS_ADDRESS=unix:path=/nonexistent \
    PATH="$work_root/bin:/usr/bin" FAKE_DIR="$work_root/fake" \
    PLUGIN_DIR="$repo_root/omarchy/plugins/vieitesss.battery" \
    QT_QPA_PLATFORM=offscreen timeout 60 quickshell -p "$work_root/config" --no-color 2>&1)
printf '%s\n' "$output" | sed -n 's/^.*qml: \(\(not \)\{0,1\}ok - .*\)$/\1/p'

if ! grep -q 'driver finished' <<< "$output" || grep -q 'not ok - ' <<< "$output" \
    || grep -F "$repo_root" <<< "$output" | grep -qE 'WARN|ERROR'; then
    printf '%s\n' "$output" >&2
    failed=1
fi
if [ -e "$work_root/fake/unexpected" ]; then
    cat "$work_root/fake/unexpected" >&2
    failed=1
fi

[ "$failed" -eq 0 ] && echo "battery tests passed"
exit "$failed"
