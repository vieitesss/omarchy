#!/bin/bash
# list.sh <base> <query>: print up to 200 absolute paths, directories ending in /.
# A query with a slash lists that folder; without one, it searches below <base>.
# When the query itself names an existing path, that path comes first.
base=$1 query=$2
unset FZF_DEFAULT_OPTS FZF_DEFAULT_OPTS_FILE FZF_DEFAULT_COMMAND
[[ $query == "~" ]] && query="~/"
exact=
if [[ -n $query ]]; then
  case $query in
    "~/"*) exact=$HOME/${query#"~/"} ;;
    /*) exact=$query ;;
    *) exact=$base/$query ;;
  esac
  if [[ -e $exact ]] && exact=$(realpath -s -- "$exact" 2>/dev/null); then
    [[ -d $exact ]] && exact=${exact%/}/
    printf '%s\n' "$exact"
  else
    exact=
  fi
fi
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
  head -n 200 | while IFS= read -r p; do
    p=${dir%/}/${p#./}
    [[ ${p%/} == "${exact%/}" ]] || printf '%s\n' "$p"
  done
