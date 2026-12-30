#!/bin/bash
# Closed-loop reruns with one plant factor changed, to the normal trial horizon.
set -euo pipefail
b="${1:-./run.sh}"
out="$2"
mkdir "$out"
for seed in 222 857; do
  size=0.65; distance=4.8; speed=4
  if [[ $seed == 857 ]]; then size=1.45; distance=6; speed=5; fi
  for change in delay turn; do
    opt=(--delay 0)
    if [[ $change == turn ]]; then opt=(--turn 6.4); fi
    args=(--lab-batch --dynamics exact --modes shared --seed "$seed" --distance "$distance" --speed "$speed" --size "$size" "${opt[@]}")
    "$b" "${args[@]}" --scenes conflict --pairs --duration 3000 > "$out/$seed-$change.jsonl"
    "$b" "${args[@]}" --scenes arc --duration 10000 >> "$out/$seed-$change.jsonl"
  done
done
