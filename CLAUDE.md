# Plan – Hinweise für Claude

Native App für iPhone und Mac (SwiftUI, SwiftData, iCloud/CloudKit). Auftraggeber: Stefan. Sprache: **Deutsch**.
Es gelten die Arbeitsregeln aus `~/App/TimeT/CLAUDE.md`, besonders: kein Homebrew, kein XcodeGen; nur Geprüftes behaupten.

## Fest
- Lokale Kopie: `~/App/plan-app`. Repo: `github.com/StefanHochuli7/plan-app`, Branch `main`.
- Git-Zugang nur über GitHub Desktop (im Terminal keine Anmeldung).
- Ziel: iOS 17+ und macOS 14+, ein Multiplattform-Target `Plan`, iPhone und iPad.
- Bundle-ID `ch.stefanhochuli.plan`, iCloud-Container `iCloud.ch.stefanhochuli.plan`, Team `D626G9UN84`.
- Projektdatei `Plan.xcodeproj/project.xcproj` (Textformat von Xcode 27.2), von Hand angelegt nach Vorlage TimeT.
- Bauen und prüfen macht Claude im Terminal mit `xcodebuild`. Stefan testet.

## Stand 8.12.2026
- Build Mac und iPhone-Simulator ohne Signierung: erfolgreich, keine Compiler-Warnungen.
- Signierter Build, Start und iCloud-Abgleich: noch nicht geprüft.
- App-Icon: vier flache Ringe (Tinte, Beere, Glut, Sonne) auf Papier. Erzeugt mit `swift tools/make-icon.swift` (CoreGraphics, keine Fremdwerkzeuge).

## Daten der Web-Version
- Die Web-Version ist das Artifact «Plan» auf claude.ai. Die Daten liegen in dessen Datenbank im Dokument `coach/state`.
- Claude kann sie mit den Artifact-Datenbankwerkzeugen lesen und als `*.plan-export.json` ablegen. In der App werden sie mit «Daten aus Plan (Web) übernehmen …» importiert (gleiche IDs werden übersprungen).

## Mac-App installieren
- `./app-bauen.sh` baut Release (signiert, Apple Development, Team D626G9UN84) und legt `Plan.app` nach `~/Applications`. Am 8.12.2026 geprüft: startet, iCloud-Berechtigungen sind in der Signatur.
- Achtung Namensgleichheit: Die Web-Version ist als `~/Applications/Claude Apps/Plan.app` installiert. Die native App ist `~/Applications/Plan.app`.

## Regeln von Stefan (verbindlich, 9.12.2026)
0. Die Spezifikation `docs/SPEC.md` ist immer aktuell: Jede Änderung an Verhalten, Design oder Daten führt im selben Commit den betroffenen Abschnitt in `docs/SPEC.md` nach (Stefan: «Führe die Spezifikation immer zu jedem Zeitpunkt aktuell!»). Massgeblich ist das Dokument SPEC.md im Claude-Projekt «Plan» (pflegt der Projekt-Thread). Darum jede Meldung an @parent mit einem Abschnitt «SPEC-Änderung:» mit genau den geänderten Fakten (Werte, Verhalten, Dateinamen).
1. Neue Einträge landen auf der äussersten Bahn und stehen in der Liste in diesem Abschnitt ganz oben (neueste zuerst, egal welche Sortierung). Ausnahme: Die Eingabe enthält Datum oder Zeit, dann nach der Zeit.
2. Bahnen und Listenabschnitte haben keine sichtbaren Namen (kein «Jetzt», «Heute», «Woche», «Später»): nicht im Kreis, nicht als Abschnittstitel, nicht in Filtern, nicht im Zieh-Hinweis. Farbe und Anordnung genügen. Die Namen bleiben nur für VoiceOver (accessibilityLabel). Bahnfarben: Sonne #FFC93C, Glut #E06F35, Beere #8E3B66, Grau-Blau #9AA3BD.
3. Die Kopfzeile im Kreis (alle Geräte) ist eine zentrierte Glas-Kapsel: Bereich über dem Datum, Papierweiss. Antippen schaltet direkt Arbeit/Privat um, kein Menü, kein Pfeil.
4. Aufgabenliste: jede Bahn ist ein volles Farbband in der kräftigen Bahnfarbe, ohne Titel und ohne Anzahl. Einträge lassen sich halten und ziehen: innerhalb eines Bands (eigene Reihenfolge, Feld `PlanTask.order`, kleiner = weiter oben) und in ein anderes Band oder nach «Irgendwann» (dann wechselt die Bahn auch im Kreis). Aufgaben mit Datum wechseln das Band nicht (wie im Kreis).
5. Farbwahl: beim Eingabefeld im Kreis und in den Aufgaben-Details vier Farbpunkte (`OrbitDots`). Ohne Wahl gilt die äusserste Bahn. Bei Aufgaben mit Datum ausgegraut.

## Fallstricke (nicht erneut herausfinden)
1. (Nur mit App Sandbox) Eine Mac-App, die Claude aus seiner Shell startet (`open`, auch `osascript ... to quit`, wenn die App nicht läuft), darf cloudd nicht erreichen. Log: `launchd: denied lookup: name = com.apple.cloudd ... Sandbox restriction`, danach CKError 6. Stefan startet die App selbst (Dock/Finder), dann geht es.
2. `log` ist in zsh ein eingebauter Befehl. Für Systemlogs `/usr/bin/log show` schreiben.
4. Mac-App ohne App Sandbox: Mit Sandbox verweigerte macOS 27 der App den Zugang zu cloudd («denied lookup ... Sandbox restriction»), auch wenn Stefan sie selbst startete. Nur aus Xcode gestartet ging es. Ohne Sandbox läuft CloudKit (8.12.2026 geprüft). Die Daten liegen dann in ~/Library/Application Support statt im Container.
5. Beide Apps fest auf CloudKit-Umgebung Development (`com.apple.developer.icloud-container-environment`), sonst landet ein Release-Build in Production und sieht die Daten des iPhones nicht. Das Log-Etikett «:Production» bei CKSchedulerActivity täuscht; massgeblich ist «environment=Sandbox».
3. Kurz nach dem Anlegen des iCloud-Containers meldete CloudKit «Bad Container (5/1014): Couldn't get container configuration from the server» (8.12.2026, 19:23 und 19:27).
6. Bildschirmfotos: `tools/screens.sh <sim-id> <datei.json>` (bauen, importieren), dann die Mitteilungs-Frage im Simulator wegtippen, dann `tools/screens.sh <sim-id>`. Die App im Simulator darf ~/Downloads nicht lesen, darum kopiert das Skript die Datei in den App-Ordner. iOS 27 fragt nach Mitteilungen auch mit `-noCloud YES`.
12. Build-Ordner immer `build.noindex/…` (`app-bauen.sh`: `build.noindex/mac`; Simulator `build.noindex/sim`, iPhone `build.noindex/ios` als `-derivedDataPath`). Sonst findet Spotlight die Build-Kopien und Launchpad zeigt mehrere «Plan» (9.12.2026). Nach Builds in Xcode selbst landet eine Kopie in `~/Library/Developer/Xcode/DerivedData/Plan-*`; die darf weg.
13. Mac-Ansichten prüfen ohne die App zu starten: `tools/mac-snapshot.sh <ordner>` rendert Details, «Neu» und Zeit (Woche, Monat) unsichtbar mit Testdaten im Speicher (Hilfsprogramm aus den App-Quellen, `tools/mac-snapshot/main.swift`). Weitere Ansichten dort ergänzen.
7. Nach `./app-bauen.sh` auf «Fertig:» prüfen; nur iOS gebaut heisst nicht, dass der Mac baut (z. B. `listSectionSpacing` gibt es auf macOS nicht → `#if os(iOS)`).
8. Kreis: «Orbit» (`Plan/OrbitView.swift`) auf iPhone, iPad und Mac (`wide` = iPad/Mac: grösser, Maus-Ziehen ohne Warten, Hover, Zeit-Regler). Die Lupe ist seit 9.12.2026 entfernt. Demo: `-demoOrbitDrag <n> -demoDragTo <ring>`, `-demoAhead <Stunden>`. Prüfen ohne Mac-Start: iPad-Simulator (gleicher Code-Pfad), Fotos mit `xcrun simctl io <id> screenshot`.
9. Sperrbildschirm/Dynamic Island: Live Activity «Fokus» im Target `PlanWidget` (nur iOS, Ordner `PlanWidget/`, gemeinsamer Code in `Shared/`). Startet mit der Stoppuhr (`Plan/FocusActivity.swift`). Projektdatei mit `xcrun xcodeproj` bearbeitet (offizielles Werkzeug von Xcode). Einbetten und Abhängigkeit haben `"platforms": [ "ios" ]`, damit der Mac-Build die Erweiterung nicht baut.
10. Live Activity: `Text(timerInterval:)` nie mit `.fixedSize()` – der Renderer (WidgetRenderer_Activities, läuft beim Simulator als Prozess auf dem Mac) stürzt dann ab (9.12.2026, Absturzbericht in ~/Library/Logs/DiagnosticReports). Feste Breite geben.
11. Simulator: `-demoAdd <Text>` legt einen Eintrag an wie das Eingabefeld. `xcrun simctl spawn <sim> defaults write ch.stefanhochuli.plan noCloud -bool YES` – sonst öffnet ein Tippen auf die Live Activity die App mit dem iCloud-Speicher, die findet keine laufende Stoppuhr und beendet die Activity. `-demoTimer <Titel>` startet eine Stoppuhr.
