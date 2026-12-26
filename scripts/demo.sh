#!/usr/bin/env bash
# Try Walkie-Talkie with two scripted teammates. Needs Node 20+ and Xcode 15.3+.
#   ./scripts/demo.sh
set -euo pipefail
cd "$(dirname "$0")/.."

[ -d server/node_modules ] || (cd server && npm ci)
echo "Building the app..."
(cd macos && swift build --product WalkieTalkie)
BIN="$(cd macos && swift build --show-bin-path)/WalkieTalkie"
exec node server/scripts/demo.js "$BIN"
