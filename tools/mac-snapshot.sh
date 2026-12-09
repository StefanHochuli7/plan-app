#!/bin/bash
# Fotos einzelner Mac-Ansichten ohne die Mac-App zu starten: kompiliert die App-Quellen (ohne PlanApp.swift)
# mit tools/mac-snapshot/main.swift zu einem Hilfsprogramm, das die Ansichten unsichtbar mit Testdaten
# im Speicher rendert (kein iCloud, keine echten Daten). Aufruf: tools/mac-snapshot.sh <zielordner>
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${1:-build.noindex/mac-snapshot}"; mkdir -p "$OUT" build.noindex
find "$PWD/Plan" -name '*.swift' ! -name PlanApp.swift > build.noindex/mac-snapshot-files.txt
echo "$PWD/tools/mac-snapshot/main.swift" >> build.noindex/mac-snapshot-files.txt
xcrun swiftc -sdk "$(xcrun --show-sdk-path --sdk macosx)" -target arm64-apple-macos14.0 -module-name Plan \
  @build.noindex/mac-snapshot-files.txt -o build.noindex/mac-snapshot-bin
(cd "$OUT" && "$OLDPWD/build.noindex/mac-snapshot-bin")
ls "$OUT"/*.png
