#!/bin/bash
# Sets up signing for your iPhone: writes Config/Local.xcconfig (kept out of git), then
# regenerates the Xcode project. Run on your Mac from the repo:  tools/setup_signing.sh
set -euo pipefail
cd "$(dirname "$0")/.."

# Your team ID is in the "Apple Development" certificate Xcode makes when you sign in.
TEAM=""
CERT=$(security find-certificate -a -c "Apple Development" -p 2>/dev/null | awk '/BEGIN/{n++} n==1' || true)
if [ -n "$CERT" ]; then
  TEAM=$(printf '%s\n' "$CERT" | openssl x509 -noout -subject 2>/dev/null | sed -n 's/.*OU *= *\([A-Z0-9]\{10\}\).*/\1/p' || true)
fi
if [ -z "$TEAM" ]; then
  echo "No Apple Development certificate yet. In Xcode: Settings › Accounts › your Apple ID ›"
  echo "Manage Certificates… › + › Apple Development. Then run this again."
  echo "(Or paste your 10-character Team ID from that Accounts page.)"
  read -r -p "Team ID (Enter to quit): " TEAM
  [ -n "$TEAM" ] || exit 1
fi

# The app ID must be unique across all of Apple, so it starts with something of yours.
DEFAULT_PREFIX="com.$(id -un | tr -cd 'a-zA-Z0-9' | tr 'A-Z' 'a-z')"
read -r -p "App ID prefix [$DEFAULT_PREFIX]: " PREFIX
PREFIX=${PREFIX:-$DEFAULT_PREFIX}

cat > Config/Local.xcconfig <<CONF
// Written by tools/setup_signing.sh. Not in git.
DEVELOPMENT_TEAM = $TEAM
BUNDLE_ID_PREFIX = $PREFIX
CONF
echo "Team $TEAM, app $PREFIX.roadtripguide (widget $PREFIX.roadtripguide.widget)"

if command -v xcodegen >/dev/null; then xcodegen; else echo "Now run: xcodegen"; fi
