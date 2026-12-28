#!/usr/bin/env bash
#
# Puts the Developer ID provisioning profile where Xcode looks for it, and prints its UUID.
#
# The profile is what lets the app use iCloud, and it names the certificates that may sign the
# app. macOS won't open one signed with any other, so this stops unless the keychain has one of them.
#
# Usage: scripts/install-provisioning-profile.sh PROFILE

set -euo pipefail

PROFILE="${1:?Usage: $(basename "$0") PROFILE}"
DIRECTORY="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"

PLIST="$(mktemp)"
trap 'rm -f "$PLIST"' EXIT
security cms -D -i "$PROFILE" -o "$PLIST"

IDENTITIES="$(security find-identity -v -p codesigning | grep "Developer ID Application" || true)"
COUNT="$(plutil -extract DeveloperCertificates raw "$PLIST")"
MATCHED=false
for ((i = 0; i < COUNT; i++)); do
    SHA1="$(plutil -extract "DeveloperCertificates.$i" raw "$PLIST" | base64 --decode | shasum | awk '{ print toupper($1) }')"
    if [[ "$IDENTITIES" == *"$SHA1"* ]]; then MATCHED=true; fi
done
if [[ "$MATCHED" != true ]]; then
    echo "The provisioning profile is for another certificate than the Developer ID one in the keychain." >&2
    exit 1
fi

UUID="$(plutil -extract UUID raw "$PLIST")"
mkdir -p "$DIRECTORY"
cp "$PROFILE" "$DIRECTORY/$UUID.provisionprofile"
echo "$UUID"
