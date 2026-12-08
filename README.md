# Plan – native App für iPhone und Mac

SwiftUI-App (iOS 17 / macOS 14) mit SwiftData. Die Daten liegen in Stefans privater iCloud-Datenbank
(CloudKit-Container `iCloud.ch.stefanhochuli.plan`) und gleichen sich zwischen iPhone und Mac ab.

**Stand:** Code geschrieben, aber noch nie gebaut oder getestet. Er muss auf dem Mac mit Xcode kompiliert werden.

## Bauen (auf dem Mac)

1. XcodeGen installieren: `brew install xcodegen`
2. Im Ordner dieses Repos: `xcodegen generate` (erzeugt `Plan.xcodeproj` aus `project.yml`)
3. `Plan.xcodeproj` in Xcode öffnen, Target **Plan** › *Signing & Capabilities* › Team wählen (bezahltes Apple-Developer-Konto).
4. Unter *iCloud* prüfen, dass CloudKit und der Container `iCloud.ch.stefanhochuli.plan` aktiv sind (Xcode legt ihn beim ersten Mal an).
5. Ziel *My Mac* oder das iPhone wählen und starten.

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
