#!/bin/bash
# insert.sh <absolute path> [base]: paste the path into the focused window,
# relative to [base] when given. The clipboard is only borrowed.
text=$1
if [[ -n ${2:-} ]]; then
  text=$(realpath -s --relative-to="$2" -- "$1")
  [[ $1 == */ ]] && text+=/
fi
printf '%s' "$text" | wl-copy --type text/plain --sensitive --foreground &
copy_pid=$!
sleep 0.15
wtype -M shift -k Insert -m shift 2>/dev/null
sleep 0.2
kill "$copy_pid" 2>/dev/null
exit 0
