#!/usr/bin/env bash
# Tests the battery plugin's record.sh on a temporary history folder.
set -uo pipefail

repo_root=$(CDPATH='' cd "$(dirname "$0")/.." && pwd -P)
record="$repo_root/omarchy/plugins/vieitesss.battery/record.sh"
work_root=$(mktemp -d "${TMPDIR:-/tmp}/omarchy-battery-history-test.XXXXXX") || exit 1
trap 'chmod -R u+w "$work_root"; rm -rf "$work_root"' EXIT
failed=0

header=time,level,energy_wh,watts,state,charger,full_wh,cycles,long_life
values=80,53.6,7.05,1,1,66.99,274,0
# 2026-01-31 23:59:30 UTC and one minute later, in February.
january=1769903970
february=1769904030
# 2026-03-01 00:00:00 UTC.
march=1772323200

check() {
    if [ "$2" = "$3" ]; then
        echo "ok - $1"
    else
        printf 'not ok - %s\n  got:      %q\n  expected: %q\n' "$1" "$2" "$3"
        failed=1
    fi
}

# An empty history folder for the next checks.
fresh() {
    history=$(mktemp -d "$work_root/XXXXXX")/history
}

lines() { printf '%s\n' "$@"; }

# Not in UTC, as months are.
export TZ=America/New_York

fresh
since=$("$record" "$history" "$((january - 60)),$values")
check "the first sample starts the month's file with a header" \
    "$(cat "$history/2026-01.csv")" "$(lines "$header" "$((january - 60)),$values")"
check "it says when the history starts" "$since" "$((january - 60))"
since=$("$record" "$history" "$january,$values")
check "the next sample is one more line" \
    "$(cat "$history/2026-01.csv")" "$(lines "$header" "$((january - 60)),$values" "$january,$values")"
check "the history still starts at the first sample" "$since" "$((january - 60))"
"$record" "$history" "$((january + 29)),$values" > /dev/null
check "a second sample in the same minute is left out" "$(tail -n 1 "$history/2026-01.csv")" "$january,$values"

# A write cut short by a crash or a power cut.
for cut in "17699" "$january,80,53.6,7.05,1,1,66.99,27" '\0\0\0'; do
    fresh
    "$record" "$history" "$((january - 120)),$values" > /dev/null
    printf "$cut" >> "$history/2026-01.csv"
    "$record" "$history" "$january,$values" > /dev/null
    check "a last line cut off as '$cut' does not spoil the next one" \
        "$(tr '\0' '?' < "$history/2026-01.csv")" "$(lines "$header" "$((january - 120)),$values" "$january,$values")"
done
fresh
mkdir -p "$history"
printf 'time,lev' > "$history/2026-01.csv"
"$record" "$history" "$january,$values" > /dev/null
check "a header cut off is written again" "$(cat "$history/2026-01.csv")" "$(lines "$header" "$january,$values")"

# A month change.
fresh
"$record" "$history" "$january,$values" > /dev/null
printf '17699' >> "$history/2026-01.csv"
since=$("$record" "$history" "$february,$values")
check "a finished month is compressed" "$(ls -A "$history")" "$(lines 2026-01.csv.gz 2026-02.csv)"
check "the compressed month keeps every whole sample" \
    "$(gzip -dc "$history/2026-01.csv.gz")" "$(lines "$header" "$january,$values")"
check "the new month has its own header" "$(cat "$history/2026-02.csv")" "$(lines "$header" "$february,$values")"
check "the history still starts in the compressed month" "$since" "$january"

# A compression that stopped half way, before and after the .gz got its name.
fresh
"$record" "$history" "$january,$values" > /dev/null
echo rubbish > "$history/.compressing"
"$record" "$history" "$february,$values" > /dev/null
check "leftovers of a stopped compression are replaced" \
    "$(ls -A "$history"; gzip -dc "$history/2026-01.csv.gz")" "$(lines 2026-01.csv.gz 2026-02.csv "$header" "$january,$values")"
ln "$history/2026-01.csv.gz" "$history/.compressing"
gzip -dc "$history/2026-01.csv.gz" > "$history/2026-01.csv"
"$record" "$history" "$((february + 60)),$values" > /dev/null
check "a month already compressed is not kept twice" "$(ls -A "$history")" "$(lines 2026-01.csv.gz 2026-02.csv)"
"$record" "$history" "$march,$values" > /dev/null
check "compressing the next month leaves the earlier one whole" \
    "$(ls -A "$history"; gzip -dc "$history/2026-01.csv.gz")" \
    "$(lines 2026-01.csv.gz 2026-02.csv.gz 2026-03.csv "$header" "$january,$values")"

# A .gz with other samples, as after the clock was wrong.
fresh
mkdir -p "$history"
lines "$header" "$((january - 600)),$values" | gzip > "$history/2026-01.csv.gz"
before=$(sha256sum < "$history/2026-01.csv.gz")
lines "$header" "$january,$values" > "$history/2026-01.csv"
since=$("$record" "$history" "$february,$values")
check "an existing .gz is never overwritten" "$(sha256sum < "$history/2026-01.csv.gz")" "$before"
check "the samples it lacks stay beside it" "$(cat "$history/2026-01.csv")" "$(lines "$header" "$january,$values")"
check "the sample is still recorded" "$(tail -n 1 "$history/2026-02.csv")" "$february,$values"
check "the history starts in the .gz" "$since" "$((january - 600))"

# A compressor that fails, and one that writes a broken file.
mkdir "$work_root/bin"
for broken in 'exit 1' 'case $1 in -d*) exec /usr/bin/gzip "$@" ;; *) echo rubbish ;; esac'; do
    printf '#!/bin/bash\n%s\n' "$broken" > "$work_root/bin/gzip"
    chmod +x "$work_root/bin/gzip"
    fresh
    "$record" "$history" "$january,$values" > /dev/null
    PATH="$work_root/bin:$PATH" "$record" "$history" "$february,$values" > /dev/null 2>&1
    check "a failed compression is reported" "$?" 1
    check "a failed compression keeps the month" \
        "$(ls -A "$history"; cat "$history/2026-01.csv")" "$(lines 2026-01.csv 2026-02.csv "$header" "$january,$values")"
    check "a failed compression keeps the new sample" "$(tail -n 1 "$history/2026-02.csv")" "$february,$values"
    "$record" "$history" "$((february + 60)),$values" > /dev/null
    check "it is compressed at the next sample" "$(ls -A "$history")" "$(lines 2026-01.csv.gz 2026-02.csv)"
done

# Fakes that log each command, fail the one in $FAILS, and run the rest.
mkdir "$work_root/spy"
cat > "$work_root/spy/spy" <<'FAKE'
#!/bin/bash
command="${0##*/} $*"
echo "$command" >> "$LOG"
if [[ $command == 'sync -- '*.csv ]]; then tail -n 1 -- "$2" >> "$LOG"; fi
[ "$command" != "${FAILS-}" ] || exit 1
PATH=/usr/bin exec "${0##*/}" "$@"
FAKE
chmod +x "$work_root/spy/spy"
for tool in cmp gzip head ln mkdir rm sync tail truncate wc; do ln -s spy "$work_root/spy/$tool"; done
export LOG="$work_root/log"
spied() { : > "$LOG"; PATH="$work_root/spy:$PATH" "$record" "$@" 2> /dev/null; }

fresh
"$record" "$history" "$january,$values" > /dev/null
spied "$history" "$february,$values" > /dev/null
check "the sample, the compressed month and its name are on the disk before the month is removed" \
    "$(grep -E '^(sync|ln|rm --|[0-9])' "$LOG")" \
    "$(lines "sync -- 2026-02.csv" "$february,$values" "sync -- .compressing" \
        "ln -- .compressing 2026-01.csv.gz" "sync -- ." "rm -- 2026-01.csv")"

# A folder that cannot be written.
fresh
mkdir "$(dirname "$history")/history"
chmod 500 "$history"
"$record" "$history" "$january,$values" > /dev/null 2>&1
check "an unwritable folder is reported" "$?" 1
chmod 700 "$history"
ln -s /dev/full "$history/2026-01.csv"
"$record" "$history" "$january,$values" > /dev/null 2>&1
check "a full disk is reported" "$?" 1

[ "$failed" -eq 0 ] && echo "battery history tests passed"
exit "$failed"
