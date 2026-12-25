#!/bin/bash
# list.sh <base> <query>: print up to 200 absolute paths, directories ending in /.
# A query with a slash lists that folder; without one, it searches below <base>.
base=$1 query=$2
unset FZF_DEFAULT_OPTS FZF_DEFAULT_OPTS_FILE FZF_DEFAULT_COMMAND
[[ $query == "~" ]] && query="~/"
if [[ -z $query || $query == */* ]]; then
  filter=${query##*/}
  dir=${query%"$filter"}
  case $dir in
    "~/"*) dir=$HOME/${dir#"~/"} ;;
    /*) ;;
    *) dir=$base/$dir ;;
  esac
  args=(--no-ignore --max-depth 1)
  [[ $filter == .* ]] && args+=(--hidden)
else
  filter=$query dir=$base
  args=(--max-depth 6)
fi
dir=$(realpath -s -- "$dir" 2>/dev/null) && [[ -d $dir ]] || exit 0
timeout 3 fd "${args[@]}" --color never --base-directory "$dir" . 2>/dev/null | head -n 50000 |
  if [[ -n $filter ]]; then fzf --scheme=path --filter "$filter"; else sort; fi |
  head -n 200 | while IFS= read -r p; do printf '%s/%s\n' "${dir%/}" "${p#./}"; done
