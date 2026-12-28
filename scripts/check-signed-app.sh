#!/usr/bin/env bash
#
# Checks that a signed app opens and may use iCloud, before anyone is sent it.
#
# The iCloud entitlement is a restricted one: if the provisioning profile inside the app doesn't
# allow it, or is for another certificate, macOS kills the app as it starts. Signing and
# notarizing it both succeed all the same, so the only way to find out is to start it.
#
# Usage: scripts/check-signed-app.sh APP

set -euo pipefail

APP="${1:?Usage: $(basename "$0") APP}"
ENTITLEMENT="com.apple.developer.ubiquity-kvstore-identifier"

codesign --verify --deep --strict "$APP"

if [[ ! -f "$APP/Contents/embedded.provisionprofile" ]]; then
    echo "The app has no provisioning profile in it." >&2
    exit 1
fi

# Starting the app, below, shows this too, but only where macOS is as strict as on a player's Mac.
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
security cms -D -i "$APP/Contents/embedded.provisionprofile" -o "$WORK/profile.plist"
codesign -d --extract-certificates="$WORK/certificate" "$APP" 2>/dev/null
SIGNER="$(base64 < "$WORK/certificate0" | tr -d '\n')"
COUNT="$(plutil -extract DeveloperCertificates raw "$WORK/profile.plist")"
ALLOWED=false
for ((i = 0; i < COUNT; i++)); do
    if [[ "$(plutil -extract "DeveloperCertificates.$i" raw "$WORK/profile.plist")" == "$SIGNER" ]]; then ALLOWED=true; fi
done
if [[ "$ALLOWED" != true ]]; then
    echo "The app's provisioning profile is for another certificate than the one that signed it." >&2
    exit 1
fi

TEAM="$(codesign -dv "$APP" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
BUNDLE_ID="$(plutil -extract CFBundleIdentifier raw "$APP/Contents/Info.plist")"
# plutil reads dots as a path, so the key's own are escaped.
STORE="$(codesign -d --entitlements - --xml "$APP" 2>/dev/null \
    | plutil -extract "${ENTITLEMENT//./\\.}" raw - 2>/dev/null || true)"
# Another value would be another store, without the history players have in this one.
if [[ "$STORE" != "$TEAM.$BUNDLE_ID" ]]; then
    echo "The app's iCloud store is '$STORE', not '$TEAM.$BUNDLE_ID'." >&2
    exit 1
fi

# With this argument the app quits as soon as it has started, before it reads or writes anything.
EXECUTABLE="$APP/Contents/MacOS/$(plutil -extract CFBundleExecutable raw "$APP/Contents/Info.plist")"
STATUS=0
perl -e 'alarm 60; exec @ARGV or exit 127' "$EXECUTABLE" --launch-check || STATUS=$?
if [[ "$STATUS" -ne 0 ]]; then
    echo "macOS wouldn't run the app, or it didn't quit when asked (exit status $STATUS)." >&2
    exit 1
fi
echo "The app opens, and may use iCloud."
