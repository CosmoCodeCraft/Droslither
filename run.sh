#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="$(pwd -P)/Droslither.app"
source ./signing.sh
deployment="$(deployment_directory)"
if [[ -d "$deployment/deployment.lock" ]]; then
  echo "A deployment is in progress. Wait for ./setup.sh to finish." >&2
  exit 1
fi
if [[ -f "$deployment/installed-path" ]]; then
  app="$(cat "$deployment/installed-path")"
fi
if [[ ! -x "$app/Contents/MacOS/Droslither" ]]; then
  echo "Droslither is not installed. Run ./setup.sh." >&2
  exit 1
fi
if [[ "${1:-}" == "--permissions" ]]; then
  [[ $# == 1 ]] || exit 2
  report="$(mktemp -d)"
  trap 'rm -rf "$report"' EXIT
  # LaunchServices gives preflight calls the same normal application identity.
  # The executable exits before creating a window or starting the mouse helper.
  /usr/bin/open -n -g -W -a "$app" --stdout "$report/result" --stderr "$report/errors" --args --check-permissions \
    2>"$report/open" || true
  if [[ -s "$report/result" ]]; then
    cat "$report/result"
  else
    cat "$report/open" >&2
    [[ ! -f "$report/errors" ]] || cat "$report/errors" >&2
    echo "macOS did not return permission preflight results." >&2
    exit 1
  fi
  exit 0
fi
if [[ $# -gt 0 ]]; then
  exec "$app/Contents/MacOS/Droslither" "$@"
fi
open -a "$app"
