#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d .cache/screen10.XXXXXXXX)
echo "Saving private traces to $out" >&2
./run.sh --lab-controls --screen > "$out/null.jsonl"
for seed in 222 857; do
  size=0.65; distance=4.8; speed=4
  if [[ $seed == 857 ]]; then size=1.45; distance=6; speed=5; fi
  common=(--lab-batch --dynamics exact --modes reference,shared --seed "$seed" --distance "$distance" --size "$size" --speed "$speed" --trace)
  ./run.sh "${common[@]}" --scenes barrier,sweeping,crossing,conflict,remains --pairs --duration 3000 > "$out/mix-$seed.jsonl"
  ./run.sh "${common[@]}" --scenes parallelFood --duration 3000 >> "$out/mix-$seed.jsonl"
  ./run.sh "${common[@]}" --scenes arc,forage --duration 10000 > "$out/arena-$seed.jsonl"
done
./run.sh --lab-batch --dynamics exact --modes shared --scenes target,flank --seed 0 --pairs --duration 1200 --remove-input --trace > "$out/blank.jsonl"
./run.sh --lab-batch --dynamics exact --seed 93 --modes shared,retina-edges --scenes frontal,approach,crossing,expanding,parallel --duration 1000 --open --trace > "$out/passive.jsonl"
python3 -B tools/outcomes.py "$out"/{mix,arena}-*.jsonl > "$out/out.jsonl"
python3 -B tools/readouts.py Droslither.app "$out/readouts" >&2
bash tools/limits.sh ./run.sh "$out/limits"
python3 -B tools/summary10.py "$out"
