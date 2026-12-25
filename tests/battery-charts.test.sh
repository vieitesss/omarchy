#!/usr/bin/env bash
# Tests the battery charts' thin.sh on made-up history.
set -uo pipefail

repo_root=$(CDPATH='' cd "$(dirname "$0")/.." && pwd -P)
plugin="$repo_root/omarchy/plugins/vieitesss.battery"
thin="$plugin/thin.sh"
work_root=$(mktemp -d "${TMPDIR:-/tmp}/omarchy-battery-charts-test.XXXXXX") || exit 1
trap 'chmod -R u+w "$work_root"; rm -rf "$work_root"' EXIT
failed=0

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

# No history.
nothing=$(lines "$february,$february,5" end)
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

[ "$failed" -eq 0 ] && echo "battery charts tests passed"
exit "$failed"
