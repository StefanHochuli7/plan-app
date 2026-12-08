# Plan – native App für iPhone und Mac

SwiftUI-App (iOS 17 / macOS 14) mit SwiftData. Die Daten liegen in Stefans privater iCloud-Datenbank
(CloudKit-Container `iCloud.ch.stefanhochuli.plan`) und gleichen sich zwischen iPhone und Mac ab.

**Stand (8.12.2026):** Xcode-Projekt `Plan.xcodeproj` angelegt (ohne XcodeGen, Format wie TimeT).
Mit Xcode 27.2 baut die App für Mac und iPhone-Simulator ohne Fehler (ohne Signierung geprüft).
Signiert und gestartet wurde sie noch nicht.

## Bauen (auf dem Mac)

1. `Plan.xcodeproj` in Xcode öffnen. Team D626G9UN84 und Signierung «Automatic» sind eingetragen.
2. Beim ersten signierten Build legt Xcode die Bundle-ID `ch.stefanhochuli.plan` und den iCloud-Container `iCloud.ch.stefanhochuli.plan` im Entwicklerkonto an.
3. Ziel Mac oder iPhone wählen und starten.

Als richtige Mac-App installieren (nach ~/Applications): `./app-bauen.sh`

Im Terminal ohne Signierung prüfen:
`xcodebuild -project Plan.xcodeproj -scheme Plan -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build`

Einstellungen liegen in `Config/`: `Info.plist` (Hintergrund-Push für iCloud) und je eine Entitlements-Datei für iOS und macOS.
Die Projektdatei bindet den Ordner `Plan` als Ganzes ein. Neue Dateien dort gehören automatisch zur App.

## Daten aus der Web-Version übernehmen

In der App unten in der rechten Spalte (iPhone: unten): «Daten aus Plan (Web) übernehmen …» und die JSON-Datei wählen.
Bereits vorhandene Einträge (gleiche ID) werden übersprungen. Persönliche Exporte (`*.plan-export.json`) nie ins Repo legen.

## Dateien

| Datei | Inhalt |
|---|---|
| `Model.swift` | Datenmodell: Aufgaben, Termine, Zeiteinträge, gespeicherte Ansichten |
| `Day.swift` | Tage, Dauer, Wiederholen, Eingabe-Kürzel, Lage im Kreis |
| `Actions.swift` | Erledigen, Wiederholen, Verschieben, Stoppuhr, Aufräumen |
| `CircleView.swift` | Der Kreis (Kern der App) |
| `BacklogView.swift` | Aufgabenliste: Suche, Labels, Prio, Sortieren, Ansichten; Erledigt; Zeit |
| `ScheduleView.swift` | Zeitplan des Tages |
| `DetailViews.swift` | Aufgabe und Termin bearbeiten |
| `Notifications.swift` | Lokale Erinnerungen (nächste 60) |
| `Importer.swift` | Übernahme der Web-Daten |
| `Theme.swift` | Farben und Schrift nach `designsystem.md` |

Schriften Outfit und Inter sind nicht eingebunden; ohne sie nutzt die App die Systemschrift.
