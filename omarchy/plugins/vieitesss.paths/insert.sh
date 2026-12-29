#!/bin/bash
# insert.sh <absolute path> [base]: paste the path into the focused window,
# relative to [base] when given. The clipboard is only borrowed.
text=$1
if [[ -n ${2:-} ]]; then
  text=$(realpath -s --relative-to="$2" -- "$1")
  [[ $1 == */ ]] && text+=/
fi
printf '%s' "$text" | timeout -k 1 1 wl-copy --type text/plain --sensitive --foreground &
sleep 0.15
# SUPER + V's own action: Ctrl+Shift+V in windows tagged as terminals, Ctrl+V in
# the rest. Shift+Insert does nothing in brex and Zen.
timeout -k 1 1 hyprctl dispatch 'o.universal_paste' >/dev/null 2>&1
wait
exit 0
