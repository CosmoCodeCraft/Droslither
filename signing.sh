#!/bin/bash
# Sourced by setup.sh. Signing preferences and keys are local to this machine.
deployment_directory() {
  printf '%s\n' "$HOME/Library/Application Support/Droslither"
}

signing_identity() {
  local saved="" requested="${DROSLITHER_SIGN_IDENTITY:-}" identities matches candidate
  if [[ -f "$project/.cache/signing-identity" ]]; then
    saved="$(cat "$project/.cache/signing-identity")"
  elif [[ -d "$installed" ]]; then
    saved="$(designated_requirement "$installed" | /usr/bin/sed -nE 's/.*certificate leaf = H"([0-9a-fA-F]{40})".*/\1/p' | /usr/bin/tr '[:lower:]' '[:upper:]')"
  fi
  if [[ -n "$saved" && -n "$requested" && "$saved" != "$requested" ]]; then
    echo "The deployment already has a pinned signing identity. See README.md before changing it." >&2
    return 1
  fi
  candidate="${saved:-$requested}"
  if [[ -z "$candidate" ]]; then
    identities="$(/usr/bin/security find-identity -v -p codesigning)"
    matches="$(/usr/bin/awk '/"Apple Development:/ { print $2 }' <<< "$identities")"
    if [[ -z "$matches" ]]; then
      # The named self-signed identity can sign without changing system trust.
      identities="$(/usr/bin/security find-identity -p codesigning)"
      matches="$(/usr/bin/awk '/"Droslither Local Development"($| \(CSSMERR_TP_NOT_TRUSTED\)$)/ { print $2 }' \
        <<< "$identities" | /usr/bin/sort -u)"
    fi
    candidate="$matches"
  fi
  if [[ ! "$candidate" =~ ^[0-9A-F]{40}$ ]]; then
    echo "Select one code-signing identity by SHA-1, or run ./create-local-signing.sh once. See README.md." >&2
    return 1
  fi
  printf '%s\n' "$candidate"
}

designated_requirement() {
  /usr/bin/codesign -dr- "$1" 2>&1 | /usr/bin/sed -n 's/^designated => //p'
}

code_hash() {
  /usr/bin/codesign -dv --verbose=3 "$1" 2>&1 | /usr/bin/sed -n 's/^CDHash=//p'
}

require_idle_installation() {
  local processes
  if ! processes="$(/bin/ps -ax -o command=)"; then
    echo "Cannot check running processes. The installation has been left in place." >&2
    return 1
  fi
  if /usr/bin/awk -v app="$1/Contents/MacOS/Droslither" '
    $0 == app || index($0, app " ") == 1 { found = 1 }
    END { exit !found }
  ' <<< "$processes"; then
    echo "Quit the installed Droslither before deploying. The running copy has been left in place." >&2
    return 1
  fi
}
