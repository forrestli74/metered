#!/bin/bash
# Installs metered into /Applications.
#   scripts/install.sh           download the latest release (no Gatekeeper prompt: curl sets no quarantine flag)
#   scripts/install.sh --build   build from this checkout instead
set -euo pipefail

DEST="/Applications/metered.app"
cd "$(dirname "$0")/.."

if [[ "${1:-}" == "--build" ]]; then
    ./scripts/build-app.sh >/dev/null
    SRC="$PWD/build/metered.app"
else
    TMP="$(mktemp -d)"
    trap 'rm -rf "$TMP"' EXIT
    curl -fsSL -o "$TMP/metered.zip" \
        "https://github.com/forrestli74/metered/releases/latest/download/metered.zip"
    ditto -x -k "$TMP/metered.zip" "$TMP"
    SRC="$TMP/metered.app"
fi

pkill -x metered 2>/dev/null || true
rm -rf "$DEST"
ditto "$SRC" "$DEST"
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true
open "$DEST"
echo "Installed $DEST"
