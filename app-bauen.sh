#!/bin/bash
# Baut Plan für den Mac (Release, signiert mit Stefans Entwicklerkonto)
# und legt Plan.app nach ~/Applications. Gleicher Ablauf wie bei den anderen Apps in ~/App.
# Aufruf im Terminal:  cd ~/App/plan-app && ./app-bauen.sh
set -euo pipefail
cd "$(dirname "$0")"
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
BUILD="build.noindex/mac"   # .noindex: Spotlight und Launchpad zeigen die Build-Kopie nicht
ZIEL="$HOME/Applications"

echo "1/2 Release-Build für den Mac ..."
xcodebuild -project Plan.xcodeproj -scheme Plan -configuration Release \
  -destination "platform=macOS,arch=arm64" -derivedDataPath "$BUILD" -quiet build

echo "2/2 Nach $ZIEL kopieren ..."
mkdir -p "$ZIEL"
# Laufende App beenden. Wichtig: "if ... is running", sonst startet AppleScript die App.
osascript -e 'if application id "ch.stefanhochuli.plan" is running then tell application id "ch.stefanhochuli.plan" to quit' 2>/dev/null || true
rm -rf "$ZIEL/Plan.app"
ditto "$BUILD/Build/Products/Release/Plan.app" "$ZIEL/Plan.app"
codesign --verify --deep --strict "$ZIEL/Plan.app"
echo "Fertig: $ZIEL/Plan.app"
# Die App nicht aus diesem Skript starten: Aus einer Claude-Shell gestartet, verweigert die Sandbox den Zugriff auf iCloud (cloudd).
