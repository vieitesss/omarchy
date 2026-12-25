#!/usr/bin/env bash
# Prints the battery history between two Unix times, thinned to equal slots,
# as many as asked for unless they would be too short. Only reads, and takes no
# lock: a month that record.sh compresses meanwhile is found under one name, the
# other, or both.
# Usage: thin.sh <history folder> <from, or 0 for the oldest sample> <to> <most slots>
#
# The first line is "from,to,slots" and the last one "end", so output that was
# cut short can be told. Between them, one line per slot with samples:
#   slot, first and last time,
#   what the battery mostly did: 1 charging, 2 running down, 3 neither,
#   level: mean, lowest, highest,
#   watts: mean and highest while charging, running down, and neither; empty
#   without a reading,
#   health in %: mean, lowest, highest,
#   cycles: highest
set -uo pipefail
# UTC, as months are. C makes grep and awk several times faster.
export TZ=UTC LC_ALL=C

history=$1
from=$2
to=$3
slots=$4
design_wh=70
# As GAP_SECONDS in Charts.js: in a shorter slot, samples with no gap between them
# could leave an empty one, which would look like a gap.
shortest_slot=120

# A whole line with believable values; anything else is damaged. Checked by
# grep, as awk takes seconds to match a year of lines.
decimals='(\.[0-9]+)?'
sample="[0-9]{10},(100|[0-9]{1,2}$decimals),[0-9]{1,3}$decimals,([0-9]{1,3}$decimals)?,[0-6],[01],[1-9][0-9]$decimals,[0-9]{1,4},[01]"

# Runs an awk program on the samples of a month that are within the range, each
# one once. The .csv goes first: record.sh removes it only once the .gz is
# there. The line ends added after a file close a last line that was cut off.
each_sample() {
    local month=$1 program=$2
    { cat -- "$month.csv"; printf '\nagain\n'; gzip -dc -- "$month.csv.gz"; echo; } 2> /dev/null \
        | grep -aE "^($sample|again)$" \
        | awk -F, -v month="$month" -v from="$from" -v to="$to" -v slots="$slots" '
            BEGIN {
                split(month, part, "-")
                # A time outside its month is damaged.
                start = mktime(part[1] " " part[2] " 01 00 00 00")
                if (start < from) start = from
                end = mktime(part[1] " " part[2] + 1 " 01 00 00 00") - 1
                if (end > to) end = to
            }
            $1 == "again" { again = 1; next }
            { time = $1 + 0 }
            time < start || time > end { next }
            again { if (time in seen) next }
            !again { seen[time] }
            '"$program"
}

# Prints the totals of each run of samples in the same slot. A slot can get
# several runs: from two months, or when the clock was set back.
total_slots='
    function finish(    g) {
        if (!count) return
        printf "%d,%d,%d,%d,%.2f,%s,%s,%.2f,%s,%s,%d", slot, first, last, count, level_sum, level_low, level_high, full_sum, full_low, full_high, cycles
        for (g = 1; g <= 3; g++) {
            printf ",%d,%d,%.2f,%s", does[g], watts_count[g], watts_sum[g], watts_high[g] + 0
            does[g] = watts_count[g] = watts_sum[g] = watts_high[g] = 0
        }
        print ""
        count = level_sum = full_sum = cycles = 0
    }
    !count || time >= slot_end || time < last {
        finish()
        slot = to > from ? int((time - from) * slots / (to - from)) : 0
        if (slot >= slots) slot = slots - 1
        slot_end = slot == slots - 1 ? to + 1 : from + (slot + 1) * (to - from) / slots
        first = time
        level_low = level_high = $2 + 0
        full_low = full_high = $7 + 0
    }
    {
        last = time
        count++
        level_sum += level = $2 + 0
        if (level < level_low) level_low = level
        else if (level > level_high) level_high = level
        full_sum += full = $7 + 0
        if (full < full_low) full_low = full
        else if (full > full_high) full_high = full
        if ($8 > cycles) cycles = $8 + 0
        # UPower counts 2 as discharging and 3 as empty.
        g = $5 == 1 ? 1 : $5 == 2 || $5 == 3 || !$6 ? 2 : 3
        does[g]++
        watts = $4
        if (watts != "") {
            watts_count[g]++
            watts_sum[g] += watts
            if (watts > watts_high[g]) watts_high[g] = watts + 0
        }
    }
    END { finish() }'

months=()
if [ -e "$history" ]; then
    cd -- "$history" && [ -r . ] || exit 1
    printf -v first_month '%(%Y-%m)T' "$from"
    printf -v last_month '%(%Y-%m)T' "$to"
    seen=
    for file in [0-9][0-9][0-9][0-9]-[0-9][0-9].csv*; do
        month=${file%%.*}
        if [[ $month != "$seen" && ! $month < $first_month && ! $month > $last_month ]]; then
            months+=("$month")
            seen=$month
        fi
    done
fi

if [ "$from" -eq 0 ]; then
    oldest=
    for month in "${months[@]}"; do
        oldest=$(each_sample "$month" '
            !oldest || time < oldest { oldest = time }
            END { if (oldest) print oldest }')
        [ -z "$oldest" ] || break
    done
    from=${oldest:-$to}
fi
most=$(((to - from) / shortest_slot))
((slots <= most)) || slots=$((most > 0 ? most : 1))

# The months are read at the same time, or a year would take too long.
totals=()
for month in "${months[@]}"; do
    exec {fd}< <(each_sample "$month" "$total_slots")
    totals+=("/dev/fd/$fd")
done

echo "$from,$to,$slots"
awk -F, -v design_wh="$design_wh" -v slots="$slots" '
    {
        s = $1
        if (!(s in count) || $2 < first[s]) first[s] = $2
        if (!(s in count) || $3 > last[s]) last[s] = $3
        if (!(s in count) || $6 < level_low[s]) level_low[s] = $6
        if (!(s in count) || $7 > level_high[s]) level_high[s] = $7
        if (!(s in count) || $9 < full_low[s]) full_low[s] = $9
        if (!(s in count) || $10 > full_high[s]) full_high[s] = $10
        if (!(s in count) || $11 > cycles[s]) cycles[s] = $11
        count[s] += $4
        level_sum[s] += $5
        full_sum[s] += $8
        for (g = 1; g <= 3; g++) {
            field = 8 + 4 * g
            does[s, g] += $field
            watts_count[s, g] += $(field + 1)
            watts_sum[s, g] += $(field + 2)
            if ($(field + 3) > watts_high[s, g] + 0) watts_high[s, g] = $(field + 3)
        }
    }
    END {
        for (s = 0; s < slots; s++) {
            if (!(s in count)) continue
            mostly = 1
            for (g = 2; g <= 3; g++) if (does[s, g] > does[s, mostly]) mostly = g
            printf "%d,%d,%d,%d,%.2f,%.2f,%.2f", s, first[s], last[s], mostly, level_sum[s] / count[s], level_low[s], level_high[s]
            for (g = 1; g <= 3; g++) {
                if (watts_count[s, g]) printf ",%.2f,%.2f", watts_sum[s, g] / watts_count[s, g], watts_high[s, g]
                else printf ",,"
            }
            printf ",%.2f,%.2f,%.2f,%d\n", full_sum[s] / count[s] / design_wh * 100, full_low[s] / design_wh * 100, full_high[s] / design_wh * 100, cycles[s]
        }
        print "end"
    }' /dev/null "${totals[@]}"
