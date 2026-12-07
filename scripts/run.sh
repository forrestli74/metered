#!/bin/bash
# Rebuild and relaunch the menu bar app.
set -euo pipefail
cd "$(dirname "$0")/.."

pkill -f "metered.app/Contents/MacOS/metered" 2>/dev/null || true
./scripts/build-app.sh >/dev/null
open "$PWD/build/metered.app" --args --open
