#!/bin/bash
# Bildschirmfotos im iPhone-Simulator mit Stefans Daten (lokal, ohne iCloud).
# Aufruf: tools/screens.sh <simulator-id> <datei.json>   (baut, installiert, importiert)
#         tools/screens.sh <simulator-id>                (nur Fotos, App bleibt installiert)
# Nach dem ersten Start fragt iOS nach Mitteilungen: einmal «Nicht erlauben» tippen, dann ohne Datei erneut aufrufen.
set -euo pipefail
cd "$(dirname "$0")/.."
S="$1"; DATA="${2:-}"; D="${DERIVED:-build.noindex/sim}"
if [ -n "$DATA" ]; then
  xcodebuild -project Plan.xcodeproj -scheme Plan -destination "platform=iOS Simulator,id=$S" -derivedDataPath "$D" CODE_SIGNING_ALLOWED=NO -quiet build
  xcrun simctl uninstall "$S" ch.stefanhochuli.plan || true
  xcrun simctl install "$S" "$D/Build/Products/Debug-iphonesimulator/Plan.app"
  # Die Datei in den App-Ordner legen: auf ~/Downloads darf der Simulator nicht zugreifen.
  C=$(xcrun simctl get_app_container "$S" ch.stefanhochuli.plan data)
  mkdir -p "$C/Documents" "$C/Library/Application Support"
  cp "$DATA" "$C/Documents/import.json"
  xcrun simctl launch --terminate-running-process "$S" ch.stefanhochuli.plan -noCloud YES -importFile "$C/Documents/import.json" >/dev/null
  echo "Importiert. Mitteilungs-Frage wegtippen, dann: tools/screens.sh $S"
  exit 0
fi
mkdir -p docs/screens
shot() { name="$1"; shift
  xcrun simctl launch --terminate-running-process "$S" ch.stefanhochuli.plan -noCloud YES -area privat "$@" >/dev/null
  sleep 4; xcrun simctl io "$S" screenshot "docs/screens/$name.png" >/dev/null 2>&1; echo "docs/screens/$name.png"; }
shot iphone-kreis -pane kreis
shot iphone-kreis-ziehen -pane kreis -demoOrbitDrag 1 -demoDragTo 2
shot iphone-kreis-vorschau -pane kreis -demoAhead 72
# Live Activity: -demoTimer <Titel> startet die Stoppuhr; dann Home bzw. Sperren und von Hand fotografieren
shot iphone-aufgaben -pane aufgaben
shot iphone-heute -pane heute
