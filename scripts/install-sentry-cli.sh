#!/usr/bin/env bash
#
# Installs one known build of sentry-cli and prints its path.
#
# The release jobs run it while the signing certificates are unlocked, so it's checked against
# a digest kept here rather than being whatever the package manager has that day. To update it,
# change both values, taking the digest from the release page:
# https://github.com/getsentry/sentry-cli/releases
#
# Usage: scripts/install-sentry-cli.sh DIRECTORY

set -euo pipefail

SENTRY_CLI_VERSION="3.8.4"
SENTRY_CLI_SHA256="b13d1efc827ba06b202e539c44e3ba3633b9b3f028e415de3392f320225ed91b"

DIRECTORY="${1:?Usage: $(basename "$0") DIRECTORY}"
SENTRY_CLI="$DIRECTORY/sentry-cli"

mkdir -p "$DIRECTORY"
curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' --retry 3 \
    --output "$SENTRY_CLI" \
    "https://github.com/getsentry/sentry-cli/releases/download/$SENTRY_CLI_VERSION/sentry-cli-Darwin-universal"
echo "$SENTRY_CLI_SHA256  $SENTRY_CLI" | shasum -a 256 --check --status || {
    rm -f "$SENTRY_CLI"
    echo "sentry-cli $SENTRY_CLI_VERSION doesn't match its digest" >&2
    exit 1
}
chmod +x "$SENTRY_CLI"
echo "$SENTRY_CLI"
