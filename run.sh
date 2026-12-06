#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ ! -x Droslither.app/Contents/MacOS/Droslither ]]; then
  ./setup.sh
fi
if [[ $# -gt 0 ]]; then
  exec ./Droslither.app/Contents/MacOS/Droslither "$@"
fi
open -a "$PWD/Droslither.app"
