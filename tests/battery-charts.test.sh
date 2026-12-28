#!/usr/bin/env bash
# Tests the battery charts on made-up history: thin.sh by itself, and the panel
# off-screen. Give a folder to also save pictures of the panel there.
set -uo pipefail

repo_root=$(CDPATH='' cd "$(dirname "$0")/.." && pwd -P)
plugin="$repo_root/omarchy/plugins/vieitesss.battery"
thin="$plugin/thin.sh"
work_root=$(mktemp -d "${TMPDIR:-/tmp}/omarchy-battery-charts-test.XXXXXX") || exit 1
trap 'chmod -R u+w "$work_root"; rm -rf "$work_root"' EXIT
failed=0
[ $# -eq 0 ] || pictures=$(realpath -- "$1")

check() {
    if [ "$2" = "$3" ]; then
        echo "ok - $1"
    else
        printf 'not ok - %s\n  got:      %q\n  expected: %q\n' "$1" "$2" "$3"
        failed=1
    fi
}

lines() { printf '%s\n' "$@"; }

# An empty history folder for the next checks.
fresh() { history=$(mktemp -d "$work_root/XXXXXX"); }

header=time,level,energy_wh,watts,state,charger,full_wh,cycles,long_life
# 2026-02-01 00:00:00 UTC.
february=1769904000

# Not in UTC, as months are.
export TZ=America/New_York

# Ten minutes in five slots of two minutes: charging, on battery, nothing for
# four minutes, and held.
fresh
lines "$header" \
    "$february,50,33.5,40,1,1,66.5,274,0" \
    "$((february + 60)),51,33.9,50,1,1,66.5,274,0" \
    "$((february + 120)),50,33.5,10,2,0,66.5,274,0" \
    "$((february + 180)),49,32.8,90,2,0,65.8,275,0" \
    "$((february + 480)),93,62.3,0,5,1,65.8,275,1" \
    "$((february + 540)),93,62.3,,5,1,65.8,275,1" > "$history/2026-02.csv"
ten_minutes=("0,$february,$((february + 60)),1,50.50,50.00,51.00,45.00,50.00,,,,,95.00,95.00,95.00,274"
    "1,$((february + 120)),$((february + 180)),2,49.50,49.00,50.00,,,50.00,90.00,,,94.50,94.00,95.00,275"
    "4,$((february + 480)),$((february + 540)),3,93.00,93.00,93.00,,,,,0.00,0.00,94.00,94.00,94.00,275")
all=$(lines "$february,$((february + 600)),5" "${ten_minutes[@]}" end)
check "each slot has its mean and extremes, and a gap has no slots" \
    "$("$thin" "$history" "$february" "$((february + 600))" 5)" "$all"
check "everything starts at the oldest sample" "$("$thin" "$history" 0 "$((february + 600))" 5)" "$all"
check "samples outside the range are left out" "$("$thin" "$history" "$((february + 120))" "$((february + 180))" 1 | cut -d, -f1-7)" \
    "$(lines "$((february + 120)),$((february + 180)),1" "0,$((february + 120)),$((february + 180)),2,49.50,49.00,50.00" end)"
check "a sample without watts has a level and no power" \
    "$("$thin" "$history" "$((february + 540))" "$((february + 599))" 1 | sed -n 2p)" \
    "0,$((february + 540)),$((february + 540)),3,93.00,93.00,93.00,,,,,,,94.00,94.00,94.00,275"

# The same month under both names, whole or in part.
gzip -k "$history/2026-02.csv"
check "a month present twice is read once" "$("$thin" "$history" 0 "$((february + 600))" 5)" "$all"
rm "$history/2026-02.csv"
check "a compressed month reads the same" "$("$thin" "$history" 0 "$((february + 600))" 5)" "$all"
gzip -dc "$history/2026-02.csv.gz" | sed '2,4d' > "$history/2026-02.csv"
gzip -dc "$history/2026-02.csv.gz" | sed '5,7d' | gzip > "$history/part"
mv "$history/part" "$history/2026-02.csv.gz"
check "a month whose two files differ has the samples of both" "$("$thin" "$history" 0 "$((february + 600))" 5)" "$all"

# Of two samples, both in one file and one in the other: counted twice, the
# shared one would move the mean from 50.
fresh
shared="$((february + 60)),90,33.5,40,1,1,66.5,274,0"
lines "$header" "$february,10,33.5,40,1,1,66.5,274,0" "$shared" | gzip > "$history/2026-02.csv.gz"
mean() { "$thin" "$history" "$february" "$((february + 600))" 1 | sed -n 2p | cut -d, -f5; }
lines "$header" "$shared" > "$history/2026-02.csv"
check "a sample in both files of a month counts once" "$(mean)" 50.00
lines "$header" again "$shared" > "$history/2026-02.csv"
check "no damaged line makes a sample count twice" "$(mean)" 50.00

# Damaged lines, each beside whole ones.
fresh
{
    lines "$header" "$february,50,33.5,40,1,1,66.5,274,0"
    lines rubbish '' "$header" "month 2026-03" ",,,,,,,," "$((february + 60)),50" \
        "$((february + 60)),150,33.5,40,1,1,66.5,274,0" "$((february + 60)),5x,33.5,40,1,1,66.5,274,0" \
        "$((february + 60)),50,33.5,40,9,1,66.5,274,0" "$((february + 60)),50,33.5,40,1,1,6650,274,0" \
        "$((february + 60)),50,33.5,40,1,1,66.5,,0" "$((february + 60)),50,33.5,4$((february + 60)),51,33.9,50,1,1,66.5,274,0" \
        "17,50,33.5,40,1,1,66.5,274,0" "$((february - 1)),50,33.5,40,1,1,66.5,274,0"
    printf '\0\0\0\n\xff\xfe\n'
    lines "$((february + 60)),51,33.9,50,1,1,66.5,274,0"
    printf '%s' "$((february + 120)),50,33"
} > "$history/2026-02.csv"
check "damaged lines are left out, and the others kept" "$("$thin" "$history" 0 "$((february + 600))" 5)" \
    "$(lines "$february,$((february + 600)),5" "${ten_minutes[0]}" end)"
lines "$header" "$((february - 60)),52,33.9,50,1,1,66.5,274,0" | gzip | head -c -4 > "$history/2026-01.csv.gz"
check "a .gz cut short gives what can be read" "$("$thin" "$history" 0 "$february" 1 | cut -d, -f1-7)" \
    "$(lines "$((february - 60)),$february,1" "0,$((february - 60)),$february,1,51.00,50.00,52.00" end)"
echo rubbish > "$history/2026-01.csv.gz"
mkdir "$history/2025-12.csv"
ln -s nowhere "$history/2025-11.csv"
check "months that cannot be read do not stop the others" "$("$thin" "$history" 0 "$((february + 600))" 5)" \
    "$(lines "$february,$((february + 600)),5" "${ten_minutes[0]}" end)"

# The clock set back an hour: the second pass over the same slots.
fresh
lines "$header" "$((february + 60)),51,33.9,50,1,1,66.5,274,0" "$february,50,33.5,40,1,1,66.5,274,0" > "$history/2026-02.csv"
check "samples out of order end in the right slot" "$("$thin" "$history" 0 "$((february + 600))" 5 | sed -n 2p)" "${ten_minutes[0]}"

# Two hours without a gap. Samples land 30 and 120 seconds apart, the most that
# is not a gap, so any slot shorter than that can be left empty.
fresh
{ echo "$header"; for ((i = 0; i < 40; i++)); do
    for second in 0 30 60; do echo "$((february + i * 180 + second)),50,33.5,40,1,1,66.5,274,0"; done
done; } > "$history/2026-02.csv"
"$thin" "$history" 0 "$((february + 7200))" 380 > "$work_root/young"
check "a short history without gaps has samples in every slot" \
    "$(sed '1d;$d' "$work_root/young" | cut -d, -f1)" "$(seq 0 $(($(head -n 1 "$work_root/young" | cut -d, -f3) - 1)))"
check "a short history still has all the detail there is" "$(($(wc -l < "$work_root/young") > 50))" 1

# No history.
nothing=$(lines "$february,$february,1" end)
fresh
check "an empty folder has no slots" "$("$thin" "$history" 0 "$february" 5)" "$nothing"
check "a missing folder has no slots" "$("$thin" "$history/none" 0 "$february" 5)" "$nothing"
echo "$header" > "$history/2026-01.csv"
check "a month with only a header has no slots" "$("$thin" "$history" 0 "$february" 5)" "$nothing"
chmod 000 "$history"
"$thin" "$history" 0 "$february" 5 > /dev/null 2>&1
check "a folder that cannot be read is a failure" "$?" 1
chmod 700 "$history"

# A year with a sample every minute, one with a peak of a single minute.
fresh
# 2027-01-01 00:00:00 UTC.
now=1798761600
TZ=UTC awk -v now="$now" -v days=365 -v awake=1 -v folder="$history" -f "$repo_root/tests/battery/history.awk"
peak=$((february + 86400 * 100 + 60))
sed -i "s/^$peak,.*/$peak,1.25,33.5,199.5,2,0,66.5,274,0/" "$history/2026-05.csv"
check "the year has 525,600 samples" "$(cat "$history"/*.csv | grep -vc time)" 525600
for file in "$history"/2026-{01,02,03,04,05,06,07,08,09,10,11}.csv; do gzip -1 "$file" & done
wait
before=$EPOCHREALTIME
"$thin" "$history" 0 "$now" 400 > "$work_root/year"
took=$(((${EPOCHREALTIME/[.,]/} - ${before/[.,]/}) / 1000))
check "a year is read in less than 2 seconds (took $took ms)" "$((took < 2000))" 1
check "a year is thinned to the slots asked for" "$(wc -l < "$work_root/year")" 402
check "a low level of a single minute is kept" "$(cut -d, -f6 "$work_root/year" | grep -cx 1.25)" 1
check "a power peak of a single minute is kept" "$(cut -d, -f11 "$work_root/year" | grep -cx 199.50)" 1

# The panel itself, off-screen, on history that ends "now".
QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input "$repo_root/tests/battery/tst_charts.qml" || failed=1
check "both languages have the same texts" \
    "$(grep -o '^  "[^"]*"' "$plugin/i18n/es.json")" "$(grep -o '^  "[^"]*"' "$plugin/i18n/en.json")"

# As in battery.test.sh.
mkdir -p "$work_root/config/Ui" "$work_root/run" "$work_root/state/history" "$work_root/new/history" "$work_root/young-panel/history" "$work_root/years/history" "$work_root/none"
chmod 700 "$work_root/run"
# Its history is a file.
mkdir "$work_root/unreadable"; touch "$work_root/unreadable/history"
ln -s /usr/share/omarchy/shell/Commons "$work_root/config/"
ln -s /usr/share/omarchy/shell/Ui/* "$work_root/config/Ui/"
ln -sf "$repo_root/tests/battery/ui/KeyboardPanel.qml" "$work_root/config/Ui/"
cp -- "$repo_root/tests/battery/charts.qml" "$work_root/config/shell.qml"
# 2026-12-30 20:00:00 UTC, in the evening of a day like the others.
now=1798660800
TZ=UTC awk -v now="$now" -v days="${pictures:+360}${pictures-40}" -v folder="$work_root/state/history" -f "$repo_root/tests/battery/history.awk"
gzip "$work_root/state/history/2026-11.csv"
TZ=UTC awk -v now="$now" -v days=0.003 -v folder="$work_root/new/history" -f "$repo_root/tests/battery/history.awk"
TZ=UTC awk -v now="$now" -v days=0.0833 -v awake=1 -v folder="$work_root/young-panel/history" -f "$repo_root/tests/battery/history.awk"
# Every 100 days for 800 days, a minute of charging and one of running down.
for ((time = now - 800 * 86400; time <= now; time += 100 * 86400)); do
    lines "$time,50,33.5,45,1,1,66.5,274,0" "$((time + 60)),50,33.5,12.5,2,0,66.5,274,0" >> "$work_root/years/history/$(TZ=UTC date -d "@$time" +%Y-%m).csv"
done

# Runs the driver with a theme and a language, and passes on its checks.
panel() {
    local theme=$1 language=$2 home output
    home=$(mktemp -d "$work_root/XXXXXX")
    mkdir -p "$home/.local/state/omarchy/current/theme"
    cp -- "/usr/share/omarchy/themes/$theme/colors.toml" "$home/.local/state/omarchy/current/theme/"
    echo "$language" > "$home/language"
    output=$(env -u WAYLAND_DISPLAY -u XDG_STATE_HOME -u XDG_CONFIG_HOME \
        HOME="$home" OMARCHY_LANGUAGE_FILE="$home/language" XDG_RUNTIME_DIR="$work_root/run" TZ=UTC \
        DBUS_SYSTEM_BUS_ADDRESS=unix:path=/nonexistent DBUS_SESSION_BUS_ADDRESS=unix:path=/nonexistent \
        PLUGIN_DIR="$plugin" WORK="$work_root" NOW="$now" PANEL_LANGUAGE="$language" PICTURES="${pictures:+$pictures/$theme-$language}" \
        QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software \
        timeout 60 quickshell -p "$work_root/config" --no-color 2>&1)
    printf '%s\n' "$output" | sed -n 's/^.*qml: \(\(not \)\{0,1\}ok - .*\)$/\1/p'
    if ! grep -q 'driver finished' <<< "$output" || grep -q 'not ok - ' <<< "$output" \
        || grep -F "$repo_root" <<< "$output" | grep -qE 'WARN|ERROR'; then
        printf '%s\n' "$output" >&2
        failed=1
    fi
}

panel tokyo-night en
if [ -n "${pictures-}" ]; then
    # The Spanish that Omarchy has; it takes the texts of es.
    panel catppuccin-latte es-MX
fi

[ "$failed" -eq 0 ] && echo "battery charts tests passed"
exit "$failed"
