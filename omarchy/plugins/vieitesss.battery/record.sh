#!/usr/bin/env bash
# Adds a sample to the battery history, compresses finished months, and prints
# the time of the oldest sample. Only one may run at a time.
# Usage: record.sh <history folder> <sample line, starting with its Unix time>
set -euo pipefail
shopt -s extglob
export TZ=UTC

header=time,level,energy_wh,watts,state,charger,full_wh,cycles,long_life
month_glob='[0-9][0-9][0-9][0-9]-[0-9][0-9].csv'
history=$1
sample=$2
time=${sample%%,*}
printf -v month '%(%Y-%m)T' "$time"
current=$month.csv
# Where a month is compressed before it gets its name.
aside=.compressing

# Drops a last line without its line end: a crash or a full disk cut it short.
drop_cut_line() {
    if [ -s "$1" ] && [ "$(tail -c 1 -- "$1" | wc -l)" -eq 0 ]; then
        truncate -s "$(head -n "$(wc -l < "$1")" -- "$1" | wc -c)" -- "$1"
    fi
}

holds_same() { gzip -dc -- "$1" | cmp -s - "$2"; }

mkdir -p -- "$history"
cd -- "$history"
trap 'rm -f -- "$aside"' EXIT

drop_cut_line "$current"
if [ ! -s "$current" ]; then
    printf '%s\n' "$header" "$sample" >> "$current"
else
    # A restarted shell takes a reading at once, maybe in a minute already recorded.
    last=$(tail -n 1 -- "$current")
    last=${last%%,*}
    if [[ ! $last =~ ^[0-9]+$ ]] || ((last / 60 != time / 60)); then
        printf '%s\n' "$sample" >> "$current"
    fi
fi
# On the disk now, so a power cut costs no earlier sample.
sync -- "$current"

for finished in $month_glob; do
    [[ $finished < $current ]] || continue
    if [ ! -e "$finished.gz" ]; then
        drop_cut_line "$finished"
        # A stopped run can leave this name on a finished .gz: unlink, never write into it.
        rm -f -- "$aside"
        gzip -9 -c -- "$finished" > "$aside"
        holds_same "$aside" "$finished"
        sync -- "$aside"
        # Unlike a rename, a link never replaces a file.
        ln -- "$aside" "$finished.gz"
    fi
    # A .gz with other samples, as after the clock was wrong, leaves both files.
    if holds_same "$finished.gz" "$finished"; then
        sync -- .
        rm -- "$finished"
    fi
done

months=($month_glob?(.gz))
oldest=${months[0]}
[ ! -e "$oldest.gz" ] || oldest+=.gz
{ read -r _ && read -r first; } < <(gzip -dcf -- "$oldest" 2>/dev/null) || first=
printf '%s\n' "${first%%,*}"
