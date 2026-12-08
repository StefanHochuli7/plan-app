#!/bin/bash
# Bildschirmfotos der drei neuen Richtungen (App muss mit tools/screens.sh <sim> <daten> installiert sein).
# Aufruf: tools/screens-neu.sh <simulator-id>
set -euo pipefail
cd "$(dirname "$0")/.."
S="$1"
shot() { name="$1"; shift
  xcrun simctl launch --terminate-running-process "$S" ch.stefanhochuli.plan -noCloud YES -area privat -pane kreis "$@" >/dev/null
  sleep 4; xcrun simctl io "$S" screenshot "docs/screens/$name.png" >/dev/null 2>&1; echo "docs/screens/$name.png"; }
shot neu-1-horizont-ruhe -circleStyle H
shot neu-1-horizont-ziehen -circleStyle H -demoDrag 0 -demoDragTo 2
shot neu-2-drehrad-ruhe -circleStyle D
shot neu-2-drehrad-ziehen -circleStyle D -demoDrag 0 -demoDragTo 2
shot neu-3-lupe-ruhe -circleStyle L
shot neu-3-lupe-lupe -circleStyle L -demoLens YES
shot neu-3-lupe-ziehen -circleStyle L -demoDrag 0 -demoDragTo 2
