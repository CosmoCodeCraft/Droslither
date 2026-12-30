#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
f="${DROSLITHER_FLYSIM:-.cache/flysim}/src"
b="${DROSLITHER_BRIDGE_DIR:-src}"
o=.cache/v09
mkdir -p "$o"
python3 "$b/prepare_metal.py" "$f/flysim_metal.m" "$o/check.m" src/Neuron.metal
clang -O2 -I "$f" -I "$b" -c tests/dynamics.c -o "$o/check.o"
clang -O2 -fobjc-arc -I "$f" "$o/check.m" "$o/check.o" -framework Foundation -framework Metal -o "$o/check"
"$o/check" > "$o/fixture.txt"
python3 tests/dynamics.py "$o/fixture.txt"
