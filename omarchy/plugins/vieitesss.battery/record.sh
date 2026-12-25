#!/usr/bin/env bash
# Adds a sample to the battery history, compresses finished months, and prints
# the time of the oldest sample. Only one may run at a time. Fails only when the
# sample may not be saved: a month that cannot be compressed is tried again at
# the next sample.
# Usage: record.sh <history folder> <sample line, starting with its Unix time>
set -euo pipefail
export TZ=UTC

header=time,level,energy_wh,watts,state,charger,full_wh,cycles,long_life
month_glob='[0-9][0-9][0-9][0-9]-[0-9][0-9].csv'
history=$1
sample=$2
time=${sample%%,*}

# 2026-01-01 UTC. An earlier time comes from a wrong clock or a damaged line.
earliest=1767225600
# Base 10, as bash reads a number that starts with 0 as octal.
valid_time() { [[ $1 =~ ^[0-9]+$ ]] && ((10#$1 >= earliest)); }

if ! valid_time "$time"; then
    echo "not recording a sample dated before 2026: $sample" >&2
    exit 1
fi
printf -v month '%(%Y-%m)T' "$time"
current=$month.csv
# Where a month is compressed before it gets its name.
aside=.compressing

# Drops a last line without its line end: a crash or a full disk cut it short.
# Each result is stored before it is used, so a command that fails stops this
# before the file is touched.
drop_cut_line() {
    local ends cut
    [ -s "$1" ] || return 0
    ends=$(tail -c 1 -- "$1" | wc -l) || return
    [ "$ends" -eq 0 ] || return 0
    cut=$(tail -n 1 -- "$1" | wc -c) || return
    truncate -s "-$cut" -- "$1"
}

holds_same() { gzip -dc -- "$1" | cmp -s - "$2"; }

# Replaces a finished month with its .gz. Runs where set -e is off, so each step
# has to say what happens when it fails.
compress() {
    if [ ! -e "$1.gz" ]; then
        drop_cut_line "$1" || return
        # A stopped run can leave this name on a finished .gz: unlink, never write into it.
        rm -f -- "$aside" || return
        gzip -9 -c -- "$1" > "$aside" || return
        holds_same "$aside" "$1" || return
        sync -- "$aside" || return
        # Unlike a rename, a link never replaces a file.
        ln -- "$aside" "$1.gz" || return
    fi
    # A .gz with other samples, as after the clock was wrong, leaves both files.
    if holds_same "$1.gz" "$1"; then
        sync -- . && rm -- "$1"
    fi
}

mkdir -p -- "$history"
cd -- "$history"
trap 'rm -f -- "$aside" || :' EXIT

drop_cut_line "$current"
if [ ! -s "$current" ]; then
    printf '%s\n' "$header" "$sample" >> "$current"
else
    # A restarted shell takes a reading at once, maybe in a minute already recorded.
    last=$(tail -n 1 -- "$current")
    last=${last%%,*}
    if ! valid_time "$last" || ((10#$last / 60 != time / 60)); then
        printf '%s\n' "$sample" >> "$current"
    fi
fi
# On the disk now, so a power cut costs no earlier sample.
sync -- "$current"

for finished in $month_glob; do
    [[ $finished < $current ]] || continue
    compress "$finished" || echo "could not compress $finished" >&2
done

# The first sample that can be read.
for month in $month_glob*; do
    [ ! -e "$month.gz" ] || month+=.gz
    while IFS=, read -r since _; do
        ! valid_time "$since" || break 2
    done < <(gzip -dcf -- "$month" 2>/dev/null)
    since=
done
printf '%s\n' "$since"
