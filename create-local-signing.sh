#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
name="Droslither Local Development"
keychain="$(/usr/bin/security default-keychain -d user | /usr/bin/sed 's/^[[:space:]]*"\(.*\)"[[:space:]]*$/\1/')"
[[ -f "$keychain" ]] || { echo "No default user keychain was found." >&2; exit 1; }
identities="$(/usr/bin/security find-identity -v -p codesigning)"
if [[ "$identities" == *'"Apple Development:'* ]]; then
  echo "An Apple Development identity is available. Use ./setup.sh." >&2
  exit 1
fi
if /usr/bin/security find-certificate -c "$name" "$keychain" >/dev/null 2>&1; then
  echo "The local certificate already exists. Keep using this identity. See README.md if signing fails." >&2
  exit 1
fi
umask 077
temp="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/droslither-signing.XXXXXXXX")"
trap 'rm -rf "$temp"' EXIT
cat > "$temp/openssl.cnf" <<'EOF'
[req]
distinguished_name = dn
prompt = no
x509_extensions = signing
[dn]
CN = Droslither Local Development
[signing]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = codeSigning
subjectKeyIdentifier = hash
EOF
/usr/bin/openssl req -x509 -newkey rsa:3072 -sha256 -days 3650 -nodes -config "$temp/openssl.cnf" \
  -keyout "$temp/key.pem" -out "$temp/cert.pem" 2>"$temp/openssl.log"
pass="$(/usr/bin/openssl rand -hex 24)"
/usr/bin/openssl pkcs12 -export -name "$name" -inkey "$temp/key.pem" -in "$temp/cert.pem" \
  -out "$temp/identity.p12" -passout fd:3 3<<< "$pass"
/usr/bin/security import "$temp/identity.p12" -k "$keychain" -f pkcs12 -P "$pass" -T /usr/bin/codesign
sha="$(/usr/bin/openssl x509 -in "$temp/cert.pem" -noout -sha1 -fingerprint | /usr/bin/sed 's/^[^=]*=//;s/://g')"
mkdir -p .cache
printf '%s\n' "$sha" > .cache/signing-identity
echo "Local signing identity installed. Build with ./setup.sh."
