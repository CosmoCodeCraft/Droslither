#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
out=$(mktemp -d .cache/paired.XXXXXXXX)
echo "Saving to $out" >&2
for spec in '110 4 1 4' '127 6 2 5' '144 5.3 1.6 3.5' '161 7 2.4 5.5'; do
  set -- $spec
  for profile in legacy exact; do
    params=(--seed "$1" --distance "$2" --offset "$3" --speed "$4" --duration 3200 --exposure 3200 --dynamics "$profile")
    ./run.sh --lab-batch "${params[@]}" --scenes trail,flank,crossing,wall --pairs > "$out/$1-$profile.jsonl"
    ./run.sh --lab-batch "${params[@]}" --scenes frontal >> "$out/$1-$profile.jsonl"
  done
done
python3 -B tools/matched.py "$out"/*.jsonl
