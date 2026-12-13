#!/bin/bash
# Packages build/metered.app into build/metered.dmg (drag metered onto Applications).
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/build-app.sh >/dev/null
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R build/metered.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"

rm -f build/metered.dmg
hdiutil create -quiet -volname metered -srcfolder "$STAGE" -ov -format UDZO build/metered.dmg
echo "$PWD/build/metered.dmg"
