#!/bin/bash
set -e
cd "$(dirname "$0")/.."
b="$PWD/run.sh"
out=$(mktemp -d .cache/sensor11.XXXXXXXX)
echo "Private traces in $out" >&2
for seed in 222 857; do
  for method in baseline motion pulse; do
    extra=()
    if [ "$method" = motion ]; then extra=(--motion-onset 2); fi
    if [ "$method" = pulse ]; then extra=(--motion-onset 2 --boost-experiment); fi
    "$b" --lab-batch --dynamics exact --modes shared --scenes trail,barrier,sweeping,flank,crossing,conflict,wall,passage --duration 2400 --seed "$seed" --pairs "${extra[@]}" --trace > "$out/$method-$seed.jsonl"
    "$b" --lab-batch --dynamics exact --modes shared --scenes frontal,approach --duration 2400 --seed "$seed" "${extra[@]}" --trace >> "$out/$method-$seed.jsonl"
  done
done
"$b" --lab-batch --dynamics exact --modes shared --scenes target,expanding,parallel --open --duration 1800 --pulse 300 --gap 240 --pairs --motion-onset 2 --trace > "$out/repeated.jsonl"
python3 -B tools/sensor11.py "$out"
