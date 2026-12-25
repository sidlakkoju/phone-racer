#!/bin/bash
# Trusted main exports only. Never execute code from the archive in this job.
set +x
set -euo pipefail
umask 077
[[ ${GITHUB_ACTIONS:-} == true && ${GITHUB_REPOSITORY_ID:-} == 1477415229 &&
   ${GITHUB_REF:-} == refs/heads/main &&
   ( ${GITHUB_EVENT_NAME:-} == push || ${GITHUB_EVENT_NAME:-} == workflow_dispatch ) ]] || exit 1
case "${1:-}" in
  dist/Roadster-Racing-macOS.zip|dist/Roadster-Setup-macOS.zip) ;;
  *) exit 2 ;;
esac
: "${MAC_CERTIFICATE_P12:?Missing certificate}" "${MAC_CERTIFICATE_PASSWORD:?Missing password}"
: "${NOTARY_KEY_P8:?Missing API key}" "${NOTARY_KEY_ID:?Missing key ID}" "${NOTARY_ISSUER_ID:?Missing issuer}"
[[ $NOTARY_KEY_ID =~ ^[A-Z0-9]{10}$ && $NOTARY_ISSUER_ID =~ ^[0-9a-fA-F-]{36}$ ]]
read -r digest _ < "$1.sha256"
[[ $digest =~ ^[0-9a-f]{64}$ ]]

dir=$(mktemp -d "$RUNNER_TEMP/roadster-sign.XXXXXXXX")
keychain="$dir/signing.keychain-db"
original=()
cleanup() {
  set +e
  if [[ ${#original[@]} -gt 0 ]]; then
    security list-keychains -d user -s "${original[@]}"
  fi
  security delete-keychain "$keychain" 2>/dev/null
  rm -rf "$dir"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

printf '%s' "$MAC_CERTIFICATE_P12" | base64 --decode > "$dir/identity.p12"
printf '%s' "$NOTARY_KEY_P8" | base64 --decode > "$dir/AuthKey_$NOTARY_KEY_ID.p8"
printf '%s' "$NOTARY_ISSUER_ID" > "$dir/issuer-id"
password=$MAC_CERTIFICATE_PASSWORD
unset MAC_CERTIFICATE_P12 MAC_CERTIFICATE_PASSWORD NOTARY_KEY_P8 NOTARY_KEY_ID NOTARY_ISSUER_ID NOTARY_PROFILE

security list-keychains -d user > "$dir/search-list"
while IFS='"' read -r _ path _; do
  if [[ -n $path ]]; then original+=("$path"); fi
done < "$dir/search-list"
[[ ${#original[@]} -gt 0 ]]
unlock=$(openssl rand -hex 32)
security create-keychain -p "$unlock" "$keychain"
security set-keychain-settings -lut 3600 "$keychain"
security unlock-keychain -p "$unlock" "$keychain"
security import "$dir/identity.p12" -k "$keychain" -P "$password" -T /usr/bin/codesign
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$unlock" "$keychain" >/dev/null
unset password unlock
rm -f "$dir/identity.p12"
security list-keychains -d user -s "$keychain" "${original[@]}"

export SIGNING_KEYCHAIN="$keychain" NOTARY_KEY_DIR="$dir"
if [[ $1 == dist/Roadster-Setup-macOS.zip ]]; then
  set -- --setup "$1"
fi
bash "$(dirname "$0")/notarize.sh" "$@" "$digest"
