#!/usr/bin/env bash
# Dedicated signing step. Never expose the key to Gradle or store it in a cache.
set -euo pipefail
umask 077
: "${NEXCHAT_KEYSTORE_BASE64:?}" "${NEXCHAT_STORE_PASSWORD:?}" "${NEXCHAT_KEY_PASSWORD:?}" "${NEXCHAT_KEY_ALIAS:?}" "${NEXCHAT_CERT_SHA256:?}"
[[ "$GITHUB_REF" == refs/heads/main ]]
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
printf '%s' "$NEXCHAT_KEYSTORE_BASE64" | base64 --decode > "$work/upload.jks"
unset NEXCHAT_KEYSTORE_BASE64
signer=$(find "$ANDROID_HOME/build-tools" -name apksigner | sort -V | tail -1)
apk=build/app/outputs/flutter-apk/app-release.apk
"$signer" sign --ks "$work/upload.jks" --ks-key-alias "$NEXCHAT_KEY_ALIAS" \
  --ks-pass env:NEXCHAT_STORE_PASSWORD --key-pass env:NEXCHAT_KEY_PASSWORD \
  --out "$work/signed.apk" "$apk"
unset NEXCHAT_STORE_PASSWORD NEXCHAT_KEY_PASSWORD
expected=$(printf '%s' "$NEXCHAT_CERT_SHA256" | tr -d ': ' | tr '[:upper:]' '[:lower:]')
actual=$("$signer" verify --print-certs "$work/signed.apk" | awk '/^(Signer #[0-9]+|V[0-9]+ Signer):? certificate SHA-256 digest:/ {print tolower($NF)}' | sort -u)
[[ "$expected" =~ ^[0-9a-f]{64}$ && "$actual" == "$expected" ]] || { echo 'Unexpected signing certificate'; exit 1; }
mv "$work/signed.apk" "$apk"
python3 tool/verify_apk.py "$apk"
sha256sum "$apk"
