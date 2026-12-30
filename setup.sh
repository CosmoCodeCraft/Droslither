#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
project="$(pwd -P)"
installed="$project/Droslither.app"
probe=false
if [[ "${1:-}" == --check ]]; then
  probe=true
  shift
elif [[ $# != 0 ]]; then
  echo "Usage: ./setup.sh [--check [probe arguments]]" >&2
  exit 2
fi
bridge="${DROSLITHER_BRIDGE_DIR:-$project/src}"
if [[ ! -f "$bridge/BrainBridge.c" || ! -f "$bridge/BrainBridge.h" || ! -f "$bridge/prepare_metal.py" ]]; then
  echo "Supply the local FlySim bridge through DROSLITHER_BRIDGE_DIR. See README.md." >&2
  exit 1
fi
source "$project/signing.sh"
deployment="$(deployment_directory)"
if "$probe"; then deployment="$project/.cache"; fi
mkdir -p "$deployment"
build_lock="$deployment/deployment.lock"
if ! mkdir "$build_lock"; then
  echo "Another Droslither build is active. See README.md before removing a stale deployment lock." >&2
  exit 1
fi
trap 'rmdir "$build_lock"' EXIT
registration="$deployment/installed-path"
if [[ -f "$registration" && "$(cat "$registration")" != "$installed" ]]; then
  echo "This account already has a canonical Droslither installation. Build from that checkout:" >&2
  cat "$registration" >&2
  exit 1
fi
if ! "$probe"; then identity="$(signing_identity)"; fi
mkdir -p "$project/.cache"
staging=""
cleanup() {
  local status=$?
  if [[ -n "$staging" ]]; then
    if [[ -d "$staging/previous" && ! -e "$installed" ]]; then
      /bin/mv "$staging/previous" "$installed" || return "$status"
    fi
    /bin/rm -rf "$staging"
  fi
  /bin/rmdir "$build_lock"
  return "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
if [[ -L "$installed" ]]; then
  echo "The canonical application path must not be a symlink." >&2
  exit 1
fi
if ! "$probe"; then require_idle_installation "$installed"; fi
staging="$(/usr/bin/mktemp -d "$project/.cache/deployment.XXXXXXXX")"
candidate="$staging/candidate"
cache="${DROSLITHER_CACHE:-$project/.cache}"
mkdir -p "$cache"
cache="$(cd "$cache" && pwd)"
flysim="${DROSLITHER_FLYSIM:-$cache/flysim}"
revision=fcd871e28956d58b7246bd69a9833a5b9a8a1a43
if [[ ! -d "$flysim/.git" ]]; then
  git init -q "$flysim"
fi
if [[ "$(git -C "$flysim" rev-parse HEAD 2>/dev/null || true)" != "$revision" ]]; then
  git -C "$flysim" fetch --depth 1 https://github.com/mikewolak/flysim.git "$revision"
  git -C "$flysim" checkout --detach "$revision"
fi
download() {
  local file="$1" url="$2"
  if [[ ! -s "$cache/$file" ]]; then
    curl --fail --location --retry 3 --continue-at - --output "$cache/$file.part" "$url"
    mv "$cache/$file.part" "$cache/$file"
  fi
}
if [[ ! -s "$cache/flywire.bin" || ! -s "$cache/points.bin" || ! -s "$cache/flywire.json" ]]; then
  download connections.csv.gz 'https://storage.googleapis.com/flywire-data/codex/data/fafb/783/connections_princeton_no_threshold.csv.gz'
  download annotations-783.tsv 'https://raw.githubusercontent.com/flyconnectome/flywire_annotations/c294fba426f5abe861289bdc1171188026646b04/supplemental_files/Supplemental_file1_neuron_annotations.tsv'
  download coordinates.csv.gz 'https://storage.googleapis.com/flywire-data/codex/data/fafb/783/coordinates.csv.gz'
  if [[ ! -x "$cache/venv/bin/python" ]]; then
    UV_CACHE_DIR="$cache/uv-cache" uv venv --python 3.11 "$cache/venv"
  fi
  if ! "$cache/venv/bin/python" -c '
from importlib.metadata import PackageNotFoundError, version
from pathlib import Path
for requirement in Path("requirements.txt").read_text().splitlines():
    name, expected = requirement.split("==")
    try:
        if version(name) != expected:
            raise SystemExit(1)
    except PackageNotFoundError:
        raise SystemExit(1)
'; then
    UV_CACHE_DIR="$cache/uv-cache" uv pip sync --python "$cache/venv/bin/python" requirements.txt
  fi
  [[ "$(md5 -q "$cache/connections.csv.gz")" == 694f7e5bd018b83c71eeb0ba55b50e7e ]] || {
    echo "Checksum mismatch for FlyWire v783 connection export" >&2; exit 1;
  }
  if [[ ! -s "$cache/connections.feather" ]]; then
    "$cache/venv/bin/python" src/normalize_connections.py "$cache/connections.csv.gz" "$cache/connections.feather"
  fi
  "$cache/venv/bin/python" src/normalize_annotations.py "$cache/annotations-783.tsv" "$cache/annotations-for-flysim.tsv"
  "$cache/venv/bin/python" "$flysim/tools/convert_flywire.py" "$cache/connections.feather" "$cache/annotations-for-flysim.tsv" "$cache/flywire.bin.part"
  mv "$cache/flywire.bin.part" "$cache/flywire.bin"
  "$cache/venv/bin/python" src/pack_geometry.py "$cache"
fi
# Pin the local packed artifacts, including the exact edge ordering of this cache.
if [[ -f "$cache/model.sha256" ]]; then
  (cd "$cache" && shasum -a 256 -c model.sha256)
else
  (cd "$cache" && shasum -a 256 flywire.bin points.bin flywire.json > model.sha256.part && mv model.sha256.part model.sha256)
fi
app="$candidate/Contents"
mkdir -p "$app/MacOS" "$app/Resources" "$cache/build"
mkdir -p "$staging/build"
if [[ -s "$cache/annotations-783.tsv" ]]; then
  python3 src/lab_rows.py "$cache/flywire.bin" "$cache/annotations-783.tsv" "$app/Resources/lab-rows.json"
fi
features=()
if grep -q 'dr_profile' "$bridge/BrainBridge.h"; then features+=(-D LAB_DYNAMICS); fi
if grep -q 'droslither_spread_phase' "$bridge/BrainBridge.h"; then features+=(-D LAB_PHASE); fi
cp src/Info.plist "$app/Info.plist"
cp src/SafariWorld.js "$app/Resources/"
cp "$flysim/LICENSE" "$app/Resources/FlySim-LICENSE.txt"
cp "$cache/flywire.json" "$app/Resources/flywire.json"
cp -c "$cache/flywire.bin" "$cache/points.bin" "$app/Resources/"
printf 'Build UTC: %s\n' "$(/bin/date -u +%Y-%m-%dT%H:%M:%SZ)" > "$app/Resources/DroslitherBuild.txt"
clang -x c -std=c11 -O3 -mmacosx-version-min=15.0 -I "$flysim/src" -c "$bridge/BrainBridge.c" -o "$staging/build/flysim.o"
python3 "$bridge/prepare_metal.py" "$flysim/src/flysim_metal.m" "$staging/build/metal.m" "$project/src/Neuron.metal"
clang -x objective-c -O3 -mmacosx-version-min=15.0 -fobjc-arc -I "$flysim/src" -c "$staging/build/metal.m" -o "$staging/build/metal.o"
swiftc ${features[@]+"${features[@]}"} -swift-version 5 -target arm64-apple-macosx15.0 -O -module-cache-path "$cache/build/swift" \
  -Xcc -I -Xcc "$flysim/src" -import-objc-header "$bridge/BrainBridge.h" src/*.swift \
  "$staging/build/flysim.o" "$staging/build/metal.o" \
  -framework Metal -framework ScreenCaptureKit -framework SceneKit -framework Carbon \
  -o "$app/MacOS/Droslither"
if "$probe"; then
  cp "$project/config.json" "$staging/config.json"
  [[ $# != 0 ]] || set -- --probe
  case "$1" in
    --probe|--mouse-probe|--vision-probe|--telemetry-probe|--frame-probe|--hud-probe|--layout-probe|--runtime-probe|--response-probe|--behavior-probe|--lab-batch|--lab-check|--lab-ui-check)
      "$candidate/Contents/MacOS/Droslither" "$@" ;;
    *) echo "Pass an isolated probe to --check." >&2; exit 2 ;;
  esac
  exit 0
fi
bundle_id=local.droslither.app
requirement="identifier \"$bundle_id\" and certificate leaf = H\"$identity\""
/usr/bin/codesign --force --sign "$identity" --timestamp=none --identifier "$bundle_id" \
  --requirements "=designated => $requirement" "$candidate"
/usr/bin/codesign --verify --deep --strict --test-requirement "=$requirement" "$candidate"
new_requirement="$(designated_requirement "$candidate")"
[[ -n "$new_requirement" ]] || { echo "The signed candidate has no designated requirement." >&2; exit 1; }
if [[ -e "$installed" ]]; then
  installed_signature="$(/usr/bin/codesign -dv "$installed" 2>&1)"
  if ! /usr/bin/grep -qx 'Signature=adhoc' <<< "$installed_signature"; then
    if [[ "$(designated_requirement "$installed")" != "$new_requirement" ]]; then
      echo "Refusing to replace an app with a different designated requirement." >&2
      exit 1
    fi
  fi
  /usr/bin/ditto -c -k --sequesterRsrc --keepParent "$installed" "$staging/rollback.zip"
  /usr/bin/unzip -tqq "$staging/rollback.zip"
  require_idle_installation "$installed"
  /bin/mv "$installed" "$staging/previous"
fi
/bin/mv "$candidate" "$installed"
if ! /usr/bin/codesign --verify --deep --strict --test-requirement "=$requirement" "$installed"; then
  /bin/mv "$installed" "$staging/failed"
  exit 1
fi
if [[ -f "$staging/rollback.zip" ]]; then
  /bin/mv -f "$staging/rollback.zip" "$project/.cache/rollback.zip"
fi
printf '%s\n' "$identity" > "$project/.cache/signing-identity"
printf '%s\n' "$installed" > "$build_lock/installed-path"
/bin/mv -f "$build_lock/installed-path" "$registration"
printf 'Installed %s\nDesignated requirement: %s\nCDHash: %s\n' \
  "$installed" "$new_requirement" "$(code_hash "$installed")"
