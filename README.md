# Plan – native App für iPhone und Mac

SwiftUI-App (iOS 17 / macOS 14) mit SwiftData. Die Daten liegen in Stefans privater iCloud-Datenbank
(CloudKit-Container `iCloud.ch.stefanhochuli.plan`) und gleichen sich zwischen iPhone und Mac ab.

**Stand (9.12.2026):** Läuft signiert auf Stefans iPhone und als Mac-App (`~/Applications/Plan.app`), iCloud-Abgleich in Betrieb.
iPhone: Kreis «Orbit», Aufgabenliste mit Farbbändern und Ziehen, Farbwahl beim Eintrag, Live Activity «Fokus».
Mac und iPad: derselbe Orbit, grösser, mit Maus, Hover und Zeit-Regler. Die vollständige Beschreibung steht in [`docs/SPEC.md`](docs/SPEC.md); sie wird bei jeder Änderung nachgeführt.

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

In der Werkzeugleiste im Zusatzmenü (in den Orten ausser Orbit): «Daten aus Plan (Web) übernehmen …» und die JSON-Datei wählen.
Bereits vorhandene Einträge (gleiche ID) werden übersprungen. Persönliche Exporte (`*.plan-export.json`) nie ins Repo legen.

## Dateien

| Datei | Inhalt |
|---|---|
| `Model.swift` | Datenmodell: Aufgaben, Termine, Zeiteinträge, gespeicherte Ansichten |
| `Day.swift` | Tage, Dauer, Wiederholen, Eingabe-Kürzel, Lage im Kreis |
| `Actions.swift` | Erledigen, Wiederholen, Verschieben, Stoppuhr, Aufräumen |
| `CirclePane.swift` | Kreis-Ort (Orbit auf allen Geräten), Ringliste, Lage im Kreis |
| `OrbitView.swift` | Orbit (iPhone, iPad, Mac): Bahnen, Planeten, Ziehen, Zeitvorschau, Eingabe mit Farbwahl |
| `RootView.swift` | Tabs bzw. Seitenleiste, Werkzeugleiste, Blatt «Neu», Stoppuhr-Leiste |
| `FocusActivity.swift` | Live Activity «Fokus» starten, nachführen, Knöpfe |
| `BacklogView.swift` | Aufgabenliste: Farbbänder, Halten und Ziehen, Suche, Filter, Ansichten; Farbpunkte; Erledigt |
| `TimeView.swift` | Zeit: Total, Säulen je Tag, Ring nach Label (Filter), Balken je Aufgabe (Swift Charts) |
| `ScheduleView.swift` | Zeitplan des Tages |
| `DetailViews.swift` | Aufgabe und Termin bearbeiten |
| `Notifications.swift` | Lokale Erinnerungen (nächste 60) |
| `Importer.swift` | Übernahme der Web-Daten |
| `Theme.swift` | Farben und Schrift |
| `PlanWidget/PlanWidget.swift` | Sperrbildschirm und Dynamic Island (nur iOS) |
| `Shared/PlanActivity.swift` | Daten und Knöpfe der Live Activity, gemeinsam für App und Erweiterung |

Die App nutzt die Systemschrift (SF Pro, SF Rounded) mit Dynamic Type.
