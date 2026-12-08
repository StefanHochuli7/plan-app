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

## Fallstricke (nicht erneut herausfinden)
1. Eine Mac-App, die Claude aus seiner Shell startet (`open`, auch `osascript ... to quit`, wenn die App nicht läuft), darf cloudd nicht erreichen. Log: `launchd: denied lookup: name = com.apple.cloudd ... Sandbox restriction`, danach CKError 6. Stefan startet die App selbst (Dock/Finder), dann geht es.
2. `log` ist in zsh ein eingebauter Befehl. Für Systemlogs `/usr/bin/log show` schreiben.
3. Kurz nach dem Anlegen des iCloud-Containers meldete CloudKit «Bad Container (5/1014): Couldn't get container configuration from the server» (8.12.2026, 19:23 und 19:27).
