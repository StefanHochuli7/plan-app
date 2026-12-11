# Plan – Spezifikation

Stand: 9.12.2026. Diese Datei beschreibt die App so, wie sie gebaut ist: genug, um sie gleich nachzubauen.
Massgebliche, ausführlichere Fassung: Dokument SPEC.md im Claude-Projekt Plan; diese Datei wird mit ihr abgeglichen.
Regel (Stefan): Jede Änderung an Verhalten, Design oder Daten führt im selben Commit den betroffenen Abschnitt hier nach.
Markierung: **[ungeprüft]** heisst gebaut, aber nicht von Hand oder auf dem Gerät ausprobiert.

---

## 1. Zweck

Plan ist ein Planer für Stefan (ADHS): Was geht mir durch den Kopf, was ist jetzt dran, was später.
Aufgaben und Termine liegen in zwei Bereichen, **Arbeit** und **Privat**. Die Hauptansicht ist ein Kreis: In der Mitte steht das, was jetzt dran ist, aussen das Spätere.
Plan ersetzt Todoist und löst eine frühere Web-Version ab (Artifact «Plan» auf claude.ai). Deren Daten lassen sich importieren (Abschnitt 13).

## 2. Plattformen und Technik

| | |
|---|---|
| Plattformen | iPhone, iPad (iOS 17+), Mac (macOS 14+), ein Multiplattform-Target `Plan` |
| Oberfläche | SwiftUI, keine Fremdbibliotheken |
| Daten | SwiftData, privat in iCloud (CloudKit-Container `iCloud.ch.stefanhochuli.plan`) |
| Bundle-ID | `ch.stefanhochuli.plan`, Team `D626G9UN84` |
| Erweiterung | `PlanWidget` (nur iOS): Live Activity «Fokus» |
| Gemeinsamer Code | `Shared/PlanActivity.swift` (App und Erweiterung) |
| Projekt | `Plan.xcodeproj/project.xcproj` (Textformat Xcode 27.2), ohne XcodeGen und ohne Homebrew |
| Sprache der Oberfläche | Deutsch (Schweiz), Datumsformat `de_CH`, Woche beginnt am Montag |

Bauen:
- Mac: `./app-bauen.sh`. Baut Release, signiert, im Ordner `build.noindex/mac` und kopiert nach `~/Applications/Plan.app`. Alle Build-Ordner enden auf `.noindex`, damit Spotlight und Launchpad nur die installierte App zeigen.
- iPhone: `xcodebuild … -allowProvisioningUpdates`, dann `xcrun devicectl device install app`.

Die Ordnerstruktur und die Startargumente für Bildschirmfotos und Tests stehen in `CLAUDE.md`.

## 3. Datenmodell (SwiftData)

Alle gespeicherten Felder haben einen Standardwert. Es gibt keine Unique-Constraints, weil CloudKit sonst nicht abgleicht.
- Tage werden als `"yyyy-MM-dd"` im lokalen Kalender gespeichert.
- Uhrzeiten werden als `"HH:mm"` gespeichert.

### PlanTask (Aufgabe)

| Feld | Typ, Standard | Bedeutung |
|---|---|---|
| uid | String, UUID | eigene ID (bleibt beim Import erhalten) |
| title, body | String, "" | Titel (max. 200 Zeichen beim Eintrag) und Notizen |
| areaRaw | String, "arbeit" | Bereich `arbeit` oder `privat` |
| created | Date, jetzt | angelegt |
| **order** | Double, 0 | eigene Reihenfolge in einem Band der Aufgabenliste, kleiner = weiter oben. Neue Einträge bekommen den kleinsten Wert − 1 |
| done, doneOn | Bool / Tag? | erledigt und an welchem Tag |
| inCircle | Bool, true | im Kreis (true) oder in «Irgendwann» (false) |
| posX, posY | Double? | Platz im Kreis bei Aufgaben ohne Datum, Einheitskreis (Radius 0…1). Der Radius bestimmt die **Bahn** |
| labels | [String] | Labels (ohne @) |
| prio | Int, 4 | 1 = hoch … 4 = keine |
| due, dueTime | Tag?, Zeit? | Datum und Uhrzeit |
| latest | Tag? | «Spätestens» |
| estimate | Int? | geschätzt, in Minuten |
| remindOff, remindBefore | Bool, Int 0 | Erinnerung aus, Minuten vorher |
| steps | [Step] | Schritte (id, text, done) |
| repeatRule | RepeatRule? | Wiederholung: `daily`, `weekdays`, `weekly` (+ ISO-Wochentage 1=Mo…7=So), `biweekly`, `monthly`, `yearly` (+ dayOfMonth) |
| cycleFrom | Tag? | bei Wiederholung: ab wann die Zeit dieser Runde zählt |
| originUID, prevDue, prevCycle, spent | | nur bei der erledigten Kopie einer wiederholten Aufgabe (Rückgängig und «Gebraucht») |
| timerStart | Date? | laufende Stoppuhr |

`inRadar`: Wiederholte Aufgaben stehen nur im Kreis, wenn ihr Tag erreicht ist. Alle anderen stehen im Kreis, wenn `inCircle` gesetzt ist.

### Appointment (Termin)

Felder: uid, title, body, areaRaw, day, time?, duration? (Minuten, Standard für Anzeige 60), remindOff, remindBefore.

### TimeEntry (Zeiteintrag)

Felder: uid, taskUID, title, areaRaw, day, minutes, how (`"stoppuhr"` oder `"hand"`).

### SavedView (gespeicherte Ansicht der Aufgabenliste)

Felder: uid, name (max. 40 Zeichen), areaRaw, labels, prio, sort.

### Bahn (Ring) einer Aufgabe

Es gibt vier Bahnen. Index 0…3 von innen nach aussen. Die Namen erscheinen nur in VoiceOver (Regel 2).

| Index | Farbe | VoiceOver-Name | Bereich des Radius rho |
|---|---|---|---|
| 0 | Sonne #FFC93C | Jetzt | ≤ 0.26 |
| 1 | Glut #E06F35 | Heute | ≤ 0.51 |
| 2 | Beere #8E3B66 | Diese Woche | ≤ 0.76 |
| 3 | Grau-Blau #9AA3BD | Später | ≤ 1.0 |

Die Bahn hängt davon ab, ob die Aufgabe ein Datum hat:
- **Ohne Datum:**
  - Mit gespeichertem Platz gilt rho = Länge von (posX, posY), höchstens 0.97.
  - Ohne Platz gilt rho = 0.87 (äusserste Bahn).
  - Eine Bahn setzen heisst: den Winkel behalten und den Radius auf die Bahnmitte legen: `[0.13, 0.385, 0.635, 0.87]`.
  - Der Winkel ohne gespeicherten Platz ist ein fester Pseudozufall aus der uid (FNV-1a).
- **Mit Datum (Aufgaben und Termine):** rho kommt aus der Zeit (`radarRho`), die Aufgabe wandert von selbst:
  - Überfällig oder Zeit erreicht: 0.02.
  - Letzte Stunde: 0.02 … 0.25.
  - Rest des Tages: 0.25 … 0.50.
  - In 1 bis 7 Tagen: 0.56 … 0.72.
  - Später: 0.78 … 0.95.
  - Ohne Uhrzeit wird 12:00 angenommen.
- Termine stehen im Kreis, bis sie vorbei sind (Ende = Beginn + Dauer, sonst 60 Min).

## 4. Abgleich (Sync)

- SwiftData mit `cloudKitDatabase: .private("iCloud.ch.stefanhochuli.plan")`. Daten gleichen zwischen iPhone, iPad und Mac ab.
- Beide Apps laufen fest auf der CloudKit-Umgebung **Development** (`com.apple.developer.icloud-container-environment`).
- Mac-App **ohne App Sandbox**: Mit Sandbox verweigerte macOS 27 den Zugang zu cloudd. Die Daten liegen darum in `~/Library/Application Support`.
- Debug-Start `-noCloud YES`: lokaler Speicher «Vorschau» ohne iCloud und ohne Mitteilungen. Nur für Simulator-Tests.
- Aufräumen bei jedem Start und beim Wechsel in den Vordergrund:
  - Erledigte Aufgaben älter als 14 Tage werden gelöscht.
  - Termine älter als 2 Tage werden gelöscht.
  - Zeiteinträge älter als 120 Tage werden gelöscht.

## 5. Aufbau der App

Fünf Orte (`Pane`), auf dem iPhone als Tabs unten, auf Mac und iPad als Seitenleiste:

| Ort | Symbol | iPhone | Mac / iPad |
|---|---|---|---|
| Kreis | circle.circle | Orbit (Abschnitt 6) | Orbit, grösser (Abschnitt 12) |
| Heute | calendar.day.timeline.left | Tagesplan | Tagesplan |
| Aufgaben | checklist | Aufgabenliste | Aufgabenliste |
| Erledigt | checkmark.circle | nach Tag gruppiert | gleich |
| Zeit | stopwatch | erfasste Zeit | gleich |

Weitere Bedienelemente:
- **Bereich:** Den Standard-Bereich wählt die Uhr: werktags 7–18 Uhr Arbeit, sonst Privat. Danach wird die Wahl gespeichert (`@AppStorage("area")`). Der zuletzt offene Ort wird ebenfalls gespeichert.
- **Werkzeugleiste:**
  - Bereich als Segment-Umschalter in der Mitte (nicht im Kreis, dort ist die Kopf-Kapsel). Auf dem iPhone hat der Kreis keine Werkzeugleiste.
  - «Neu» (+, ⌘N) öffnet das Blatt «Neue Aufgabe / Neuer Termin».
  - Im Zusatzmenü: «Daten aus Plan (Web) übernehmen …».
- **Details:**
  - iPhone: als Blatt (mittel/gross).
  - Mac und iPad: als Inspector rechts (320–520 pt).
- Die Akzentfarbe folgt dem Bereich: Arbeit = Tinte (dunkel: #CBD3E6), Privat = Beere (dunkel: #DE9DBE).

## 6. Kreis: «Orbit»

Datei `Plan/OrbitView.swift`. Gilt für iPhone, iPad und Mac. Was auf iPad und Mac anders ist, steht in Abschnitt 12.

### Bild

- Nachthimmel: radialer Verlauf in Tinte mit 70 festen Sternen (Seed 7, flackern nicht). Die Ansicht ist immer dunkel.
- In der Mitte steht die **Sonne** (Radius 48 pt). Sie zeigt die laufende Aufgabe, sonst die in die Sonne gezogene (pro Bereich gemerkt, `@AppStorage` «sunArbeit»/«sunPrivat», nur solange sie auf Bahn 0 ist), sonst die pausierte (mit ⏸ und eingefrorener Zeit, gedämpft), sonst die erste der Bahn 0. Wer die Stoppuhr startet, wird ebenfalls zur gemerkten Sonne (`Actions.startTimer`). Die Zeit in der Sonne ist die **Gesamtzeit der Aufgabe** (gebuchte Minuten plus laufende Runde), dieselbe Zahl wie in den Details und auf dem Sperrbildschirm.
  - Titel bis 2 Zeilen, darunter die laufende Zeit oder die Uhrzeit.
  - Ohne Aufgabe steht dort «Frei».
- **Gelber Ring um die Sonne (Bahn 0):** ein Kreis (nicht gestaucht) mit Radius 62 pt, gestrichelt (2.5/4), Sonnengelb mit Deckkraft 0.5; beim Ziehen darüber durchgezogen, 2 pt, mit Schein.
  - Die übrigen Einträge der Bahn 0 (alle ausser dem in der Sonne) kreisen darauf als Planeten in Sonnengelb (8 pt), gleichmässig verteilt, im Uhrzeigersinn, 240 s pro Umlauf, Startwinkel 0.5 (Stefan, 9.12.2026). Auch datierte Einträge der Bahn 0 laufen auf diesem Ring (weisser Rand), nicht auf ihrem Zeit-Radius.
  - Beschriftung, Antippen, Halten und Ziehen wie bei den anderen Planeten. Ziehen auf den gelben Ring legt die Aufgabe auf Bahn 0.
  - **In die Sonne ziehen** (Stefan, 10.12.2026; `makeSun`): Loslassen auf der Sonnenscheibe (Abstand zur Mitte < 40 pt × Massstab, also Sonnenradius − 8) macht die Aufgabe zur Sonne, auch von einer anderen Bahn aus (sie kommt auf Bahn 0). Die bisherige Sonnenaufgabe wandert auf den gelben Ring (undatiert: auf Bahn 0 gelegt; datiert bleibt sie, wo ihr Datum sie hinlegt). Lief ihre Stoppuhr, wird sie in diesem Moment pausiert (`Actions.pauseTimer`: Zeit gebucht, Details zeigen ⏹ und ▶). Haptik Erfolg, Federanimation. Während des Ziehens über der Sonne leuchtet der gelbe Ring, der Hinweis zeigt Farbpunkt → `sun.max.fill` (VoiceOver: «Loslassen: in die Sonne, diese Aufgabe zuerst»). Ziehen der Sonnenaufgabe selbst auf die Sonne ändert nichts.
  - Höchstens 8 auf dem Ring; der Rest erscheint als Chip «● + n» unten wie bei den anderen Bahnen. Der frühere Chip «+ n» unter der Sonne entfällt.
- **Drei Bahnen** als Ellipsen (Radien x 96 / 140 / 184 pt bei 400 pt Breite):
  - Höhe = 0.78 × Breite, auf hohen Bildschirmen bis 0.98.
  - Gestrichelt (2.5/4), Bahnfarbe mit Deckkraft 0.68, Linie 1 pt.
  - Gross skaliert nach `min(Breite/400, Höhe/360)`, begrenzt auf 0.7…1.6.
- **Planeten:** ein Punkt in Bahnfarbe (Durchmesser 8 / 7 / 5.5 pt) mit Glanz.
  - Aufgaben mit Datum haben einen weissen Rand.
  - Aufgaben mit Datum liegen auf ihrem Zeit-Radius, also auch zwischen den Bahnen.
- **Beschriftung:** Titel in 11 pt, höchstens 150 pt breit, sonst mit «…» gekürzt.
  - Platzsuche: rechts/links (nach aussen zuerst), dann oben/unten. Dringendste zuerst.
  - Keine Überlappung, auch nicht mit der Sonne (Scheibe mit Radius 52 pt). Ohne freien Platz bleibt der Planet ohne Titel.
  - **Ruhige Beschriftung** (Stefan, 9.12.2026: «flackern»): Jede Beschriftung behält ihren Platz (Seite und Breite), solange er frei bleibt (`LabelSpot` in `OrbitFrame.labels`, von Bild zu Bild gemerkt). Nur Beschriftungen ohne gültigen Platz suchen neu, Dringendste zuerst. Eine ausgeblendete Beschriftung bleibt mindestens 1 s aus; eine gekürzte bekommt ihre volle Breite auf derselben Seite erst zurück, wenn sie seit 1 s steht und dort Platz ist. Neu erscheinende oder verschobene Beschriftungen blenden in 0.25 s ein (nicht bei «Bewegung reduzieren» und beim Ziehen).
  - Debug-Messung: Startargument `-labelStats YES` schreibt alle 20 s die Zahl der Beschriftungswechsel in die Konsole (`LABELSTATS`).
  - Datierte Titel tragen ein Uhr- bzw. Kalender-Symbol.
- **Höchstens 8 / 10 / 14 / 18 Planeten** pro Bahn (Bahn 0 bis 3). Der Rest erscheint als Chip «● + n» unten. Antippen öffnet die Liste dieser Bahn als Blatt, Titel = Farbpunkt.
- Die Planeten kreisen langsam: 240 / 360 / 540 / 720 s pro Umlauf (Bahn 0 bis 3). Benachbarte Bahnen laufen gegenläufig: Bahn 0 (Sonne) und Bahn 2 (Beere) im Uhrzeigersinn, Bahn 1 (Glut) und Bahn 3 (Grau-Blau) gegen den Uhrzeigersinn (`O.dir = [-1, 1, -1, 1]`). Startwinkel `[0.5, -0.35, 0.9, 2.2]`. Bei «Bewegung reduzieren» steht alles still.
- Bahnen haben **keine sichtbaren Namen** (Regel 2).

### Kopf-Kapsel

- Zentrierte Glas-Kapsel unter der Dynamic Island. Darin der Bereich (Papierweiss, ohne Pfeil), darunter das Datum «Mittwoch, 9. Dezember» (Papier, Deckkraft 0.6).
- **Ein Tipp bzw. Klick auf die Kapsel schaltet direkt um** zwischen Arbeit und Privat, ohne Menü (iPhone, iPad, Mac). Der Bereichsname gleitet dabei nach oben hinaus, der neue kommt von unten (Animation snappy). Auf iOS gibt es die Haptik «selection».
- Glas: Liquid Glass ab iOS 26, sonst Material.
- Die Kapsel wächst mit der Schriftgrösse höchstens bis xxLarge.

### Gesten

| Geste | Wirkung |
|---|---|
| Kurz tippen (< 0.35 s, < 8 pt bewegt) auf Planet, Titel oder Sonne | Details öffnen |
| 0.4 s stillhalten auf Planet ohne Datum | Planet hebt sich (Haptik mittel), Titel schwebt darüber, die Zielbahn leuchtet, unten Hinweis «Farbe → Farbe» |
| Loslassen auf anderer Bahn | Aufgabe wechselt die Bahn (Haptik Erfolg). Innerhalb des gelben Rings gilt Bahn 0 |
| Loslassen auf der Sonnenscheibe | Aufgabe wird die Sonne; die bisherige wandert auf den gelben Ring, ihre laufende Stoppuhr pausiert |
| Halten auf Aufgabe mit Datum | Haptik Warnung und Hinweis «Aufgaben mit Datum wandern von selbst» (2 s) |
| Zwei Finger drehen | Zeitvorschau: Eine Umdrehung entspricht einer Woche voraus, Chip «Vorschau: in n Std / Tagen». Beim Loslassen federt die Zeit zurück |

### Eingabe unten

- Glasfeld «Was geht dir durch den Kopf?» mit ✦ in Sonnengelb. Mit Text erscheint der Pfeil-Knopf.
- **Farbwahl:** Beim Tippen ins Feld erscheinen darüber vier Farbpunkte (`OrbitDots`, 16 pt) in einer Glaskapsel, ohne Namen.
  - Vorgewählt ist die äusserste Bahn.
  - Ein anderer Punkt legt den neuen Eintrag auf diese Bahn. Gilt nur ohne Datum in der Eingabe.
  - Nach dem Absenden springt die Wahl wieder nach aussen.
- Kürzel und Regeln wie in Abschnitt 7.

## 7. Eingabe und Kürzel

Eingabewege:
- Feld im Orbit.
- Blatt «Neu»: Segment Aufgabe/Termin.
  - Aufgabe: Feld mit Kürzel, linksbündig ohne Zeilenbeschriftung (Platzhalter «Was geht dir durch den Kopf?»).
  - Termin: Titel (linksbündig, ohne Zeilenbeschriftung), Datum, Uhrzeit ein/aus, Beginn.

Kürzel (wie Todoist, Reihenfolge egal):

| Kürzel | Wirkung |
|---|---|
| `@label` | Label (max. 30 Zeichen) |
| `p1` … `p4` | Priorität |
| `~45`, `~1:30`, `~2h`, `~90min` | Schätzung |
| `heute`, `morgen`, `übermorgen`, `24.12.`, `24.12.2027` | Datum. Ohne Jahr und schon vorbei: nächstes Jahr |
| `14:00` oder `14.00` | Uhrzeit (ohne Datum: heute) |
| `bis 24.12.` | Spätestens |
| `täglich`, `werktags`, `wöchentlich`, `monatlich`, `jährlich`, `montags` … `sonntags` | Wiederholung. Mehrere Wochentage möglich |

Neue Einträge (Regel 1):
- Sie landen auf der **äussersten Bahn**, ausser es ist eine Farbe gewählt.
- Mit Datum oder Zeit landen sie nach der Zeit.
- In der Aufgabenliste stehen sie **zuoberst** in ihrem Band.

## 8. Aufgabenliste («Aufgaben»)

Datei `Plan/BacklogView.swift`.

### Aufbau

- Native Liste (iOS: plain) mit Suche «Aufgaben durchsuchen». Gesucht wird in Titel, Notizen und Labels.
- **Filtermenü:**
  - Sortieren nach Priorität, Datum, Neueste zuerst oder Titel.
  - Priorität.
  - Labels.
  - Gespeicherte Ansichten (speichern, wählen, löschen).
  - Aktive Filter zeigt eine Zeile mit «Zurücksetzen».
- **Farbbänder (Regel 4):** Jede Bahn ist ein volles Band in ihrer kräftigen Farbe (`OrbitTint.pure`), ohne Titel und ohne Anzahl.
  - Jedes Band beginnt mit einem 6 pt dünnen Farbstreifen. Er bleibt auch bei leerem Band, damit man hineinziehen kann.
  - Text, Kreis, «!!!», Metazeile (Deckkraft 0.78), Labels und Symbole stehen in einer Farbe: Tinte auf Sonne, Glut und Grau-Blau, Papier auf Beere.
- **Irgendwann:** Unter den Bändern steht die Zeile «Irgendwann» (Ablage-Symbol), danach die Aufgaben ausserhalb des Kreises, normal gefärbt.
- **Reihenfolge in einem Band:** nach `order`.
  - Bei Gleichstand gilt im äussersten Band «neueste zuerst», sonst die gewählte Sortierung.
  - Wiederholte Aufgaben stehen im Band ihrer Zeit.

### Zeile (TaskRow)

- Runder Haken: Farbe nach Priorität, Antippen = erledigt.
- «!», «!!» oder «!!!» bei Priorität 3, 2 oder 1.
- Titel, darunter die Metazeile: Datum (Heute/Morgen/Gestern/«Mo 14.12.») mit Zeit, Wiederholung, «spätestens …», Schätzung. Überfällig erscheint sie in Glut, auf Bändern halbfett.
- Labels als @label.
- Rechts das Stoppuhr-Symbol (falls die Uhr läuft) und ◉ «Im Kreis».
- Antippen öffnet die Details.

### Wischen

- Von links (ganz durchziehen möglich): «Als erledigt markieren» (`checkmark`) bzw. «Wieder öffnen» (`arrow.uturn.backward`), in der Bereichsfarbe (wie das Häkchen in «Erledigt»). Danach der Hinweis «Rückgängig».
- Von rechts: Löschen; ausserdem «Irgendwann» bzw. «In den Kreis» in Beere. Bei wiederholten Aufgaben fehlt diese zweite Aktion.

### Halten und ziehen

- Halten hebt den Eintrag an, er folgt dem Finger. Es gibt keinen Bearbeiten-Modus.
- iPhone und iPad: In der Aufgabenliste gibt es **kein Kontextmenü**. Die Liste «Erledigt» hat es weiter, mit «Als erledigt markieren» / «Wieder öffnen», Irgendwann, Verschieben, Bereich und Löschen.
- Mac: Ziehen mit der Maus; das Kontextmenü (Rechtsklick) bleibt.
- **Ablageziel:** Das Band der Zeile darüber gilt. Ganz oben gilt Bahn 0.
- **Innerhalb des Bands:** neue Reihenfolge. `order` wird für das ganze Zielband neu nummeriert (0, 1, 2 …) und gespeichert. Haptik Erfolg.
- **In ein anderes Band:** Die Aufgabe wechselt auch im Kreis auf diese Bahn.
  - Aufgaben mit Datum wechseln nicht. Haptik Warnung, sie springen zurück.
- **Nach Irgendwann:** `inCircle = false`, Platz gelöscht. Wiederholte Aufgaben dürfen nicht dorthin (Warnung).
- **Aus Irgendwann:** wieder in den Kreis. Ohne Datum kommt die Aufgabe auf die Zielbahn.
- Im Simulator mit echten Gesten geprüft:
  - innerhalb eines Bands
  - zwischen Gelb und Orange
  - Aufgabe mit Datum springt zurück
- **[ungeprüft]** auf dem echten iPhone, das Ziehen von und nach «Irgendwann» sowie das Ziehen auf dem Mac.
- Bekannt: Im Simulator hat die Liste beim Halten einmal gescrollt, statt anzuheben. Die Ursache ist offen.

## 9. Details

### Aufgabe

Formular mit «Fertig». Abschnitte in dieser Reihenfolge:

1. **Titel** und **Notizen** (gleich beim Termin, iPhone, iPad und Mac):
   - Titel: linksbündig, volle Breite, ohne Zeilenbeschriftung, Platzhalter «Titel», title3 halbfett, mehrzeilig (`TitleField`).
   - Notizen **auf- und zuklappbar, beim Öffnen der Details immer zugeklappt** (Stefan, 9.12.2026; pro Aufgabe neu, `.id(uid)`). Kopfzeile: Symbol `note.text`, zugeklappt die erste Notizzeile als einzeilige graue Vorschau (ohne Listenzeichen «- », «• », «* »; leer: «Notizen» in Tertiärgrau), rechts ein Chevron (zu ›, auf ⌄). Antippen der Kopfzeile klappt auf und setzt den Cursor ins Schreibfeld; erneutes Antippen klappt zu. VoiceOver: «Notizen», Wert «aufgeklappt» bzw. die Vorschau.
   - Aufgeklappt: echtes Schreibfeld (`NotesEditor`, TextEditor), linksbündig, volle Breite, Platzhalter «Notizen», mindestens 132 pt hoch (etwa 6 Zeilen), wächst mit dem Text, Return macht eine neue Zeile. Auf dem Mac mit dezentem Hintergrund (4 % Primärfarbe) und feinem Rand (Radius 8).
2. **Bahn:** Vier Farbpunkte (`OrbitDots`, 22 pt), die aktuelle Bahn ist markiert (Ring und Glanz). Antippen legt die Aufgabe auf diese Bahn und zuoberst in ihr Band.
   - Bei Datum ausgegraut, mit Fusszeile «Mit Datum wandert die Aufgabe von selbst.».
   - In «Irgendwann» ist kein Punkt markiert; ein Punkt holt die Aufgabe in den Kreis.
   - **Erledigt direkt darunter**, zwischen Farben und Stoppuhr (Stefan, 9.12.2026; `DoneButton`, überarbeitet nach Apple HIG, 9.12.2026: Aktion und Zustand getrennt, Knopf benennt immer die Handlung):
     - **Offen:** Hauptknopf «Als erledigt markieren» mit Symbol `checkmark`: gefüllte Kapsel volle Breite, mindestens 50 pt hoch, in der Bereichsfarbe (`Theme.area`), Schrift body halbfett, weiss (Dark Mode: Tinte #1B1F2B, weil die Bereichsfarbe dort hell ist). Antippen: Symbol wechselt zu `checkmark.circle.fill` (`contentTransition(.symbolEffect(.replace))`), Haptik Erfolg (`sensoryFeedback(.success)`), nach 0,35 s wird abgehakt und die Details schliessen; danach erscheint der Hinweis «Rückgängig» (siehe unten). VoiceOver: «Als erledigt markieren».
     - **Erledigt:** oben eine Statuszeile (kein Knopf) `checkmark.circle.fill` in der Bereichsfarbe und «Erledigt heute» / «Erledigt gestern» / «Erledigt am <Tag>» (aus `doneOn`); darunter der Zweitknopf «Wieder öffnen»: umrandete Kapsel (Rand 1 pt, Bereichsfarbe 50 %), Schrift in Bereichsfarbe, mindestens 44 pt hoch. Antippen öffnet die Aufgabe wieder und schliesst die Details. VoiceOver-Hinweis: «Die Aufgabe ist danach wieder offen.»
   - **Hinweis «Rückgängig»** (`UndoDone`, `UndoDoneToast`, alle Geräte): Nach jedem Abhaken (Details-Knopf, Kästchen in der Liste, Wischen, Kontextmenü) erscheint unten eine Kapsel (`regularMaterial`, mindestens 48 pt hoch, höchstens 460 pt breit, Schatten): `checkmark.circle.fill` in Bereichsfarbe, «Erledigt: <Titel>» (einzeilig, hinten gekürzt), rechts der Knopf «Rückgängig» in Bereichsfarbe. Er bleibt 6 s und gleitet von unten ein. Abstand unten 150 pt auf dem iPhone (über Eingabefeld und Tab-Leiste), sonst 24 pt. «Rückgängig» öffnet die Aufgabe wieder (bei Wiederholungen: die neu angelegte erledigte Kopie). `Actions.toggle` gibt dazu die uid der nun erledigten Aufgabe zurück und speichert sofort (`ctx.save()`). Debug: `-undoSeconds <s>` ändert die Dauer.
   - **Stoppuhr darunter** (eigener Abschnitt, nur bei offenen Aufgaben; Stefan, 9.12.2026): nur Symbole, kein Text (`StopwatchButton`). Die Zeile ist als Stoppuhr erkennbar (Stefan, 9.12.2026): eine Kapsel in Glut (Füllung 7 %, Rand 1 pt mit 22 %; läuft: 12 % und 45 %). Links das Symbol `stopwatch` (title2 halbfett, Glut; läuft: volle Deckkraft und pulsiert mit `symbolEffect(.pulse)`, sonst 55 %), daneben die Zeit (title3 halbfett, Ziffern fester Breite), rechts die runden Knöpfe 44 pt (Symbol in Glut auf Glut 14 %). VoiceOver: Gruppe «Stoppuhr», Knöpfe «Start», «Pause», «Weiter», «Stopp».
     - Ruht: Zeit = bisher gebuchte Zeit der Aufgabe (0:00 ohne Buchung) in Tertiärgrau; rechts ▶ `play.fill` (Start).
     - Läuft: laufende Gesamtzeit der Aufgabe (wie Sonne und Sperrbildschirm) in Glut; rechts ⏹ `stop.fill` und ⏸ `pause.fill`.
     - Pausiert: eingefrorene Zeit in Grau; rechts ⏹ und ▶ (Weiter).
3. **Planen:**
   - Priorität (Keine/Niedrig/Mittel/Hoch).
   - Datum (Tag, Uhrzeit, Erinnern).
   - Spätestens.
   - Wiederholen (Nie, Täglich, Werktags, Wöchentlich, Alle 2 Wochen, Monatlich, Jährlich). Bei Wöchentlich zusätzlich Wochentag-Knöpfe Mo–So.
4. **Labels:** Liste, «Label hinzufügen», höchstens 12.
5. **Schritte:** abhaken, löschen, «Neuer Schritt».
6. **Zeit:**
   - «Geschätzt» (z. B. 45 oder 1:30).
   - «Gebraucht». Bei Wiederholung «Gebraucht (diese Runde)».
   - «Nachtragen am» mit Dauer und «Eintragen».
7. **Aktionen:** («Als erledigt markieren» / «Wieder öffnen» steht oben unter den Farben, hier nicht mehr)
   - Nach Irgendwann / In den Kreis holen.
   - Verschieben: Morgen, Nächste Woche (Montag), Ohne Datum; bei Wiederholung zusätzlich «Diesmal auslassen».
   - Nach Arbeit/Privat.
8. **Aufgabe löschen.**

### Wiederholte Aufgabe erledigen

- Es entsteht eine erledigte Kopie für «Erledigt»; die Aufgabe springt auf den nächsten Tag.
- Wird die Kopie wieder geöffnet, macht das die Runde rückgängig.

### Termin

- Titel und Notizen wie bei der Aufgabe (`TitleField`, `NotesEditor`).
- Tag, Uhrzeit, Beginn, Erinnern.
- Dauer.
- Aktionen: Nach Arbeit/Privat, Termin löschen.

## 10. Heute (Tagesplan)

- Kopf: Datum mit Vortag / Heute / Folgetag.
- «Ganztägig» für Einträge ohne Zeit. Heute erscheinen dort auch überfällige Aufgaben, mit «· überfällig».
- Zeitachse 06–23 Uhr, 44 pt pro Stunde.
- **Blöcke:**
  - Termine in Glut, Aufgaben in der Bereichsfarbe.
  - Fläche 14 %, links ein 3-pt-Strich.
  - Höhe nach Dauer bzw. Schätzung (Aufgabe sonst 30 Min).
  - Überlappende Blöcke teilen sich die Breite in Spuren.
- **Jetzt-Linie** in Glut.
- Die Ansicht scrollt zu Beginn zur aktuellen Stunde.

## 11. Stoppuhr, Zeit und Live Activity «Fokus»

### Stoppuhr

- Es läuft immer nur eine Stoppuhr; eine neue hält die alte an.
- Beim Anhalten entsteht ein Zeiteintrag (gerundete Minuten, erst ab 1 Minute).
- Erledigen hält die Uhr an.
- **Pause** (Details oder Sperrbildschirm, `Actions.pauseTimer`): bucht die Zeit bis jetzt wie Anhalten; die Aufgabe bleibt Fokus (Sonne, Live Activity) mit eingefrorener Zeit. **Weiter** startet die Uhr neu, **Stopp** beendet die Pause (`Actions.endTimer`).
- **Ein Startpunkt für alle Anzeigen** (`Actions.focusSince`): `timerStart − gebuchte Minuten × 60`. Sonne, Details (`StopwatchButton`) und Live Activity zählen von diesem Zeitpunkt mit `Text(timerInterval:)` hoch und zeigen darum dieselbe Gesamtzeit im selben Format (m:ss, ab 1 Stunde h:mm:ss). Pausiert zeigen alle drei `pausedSeconds` im selben Format. (Vorher zählte die Sonne nur die laufende Runde ab `timerStart`; Stefan, 9.12.2026.)
- **Weiter nach Pause:** Die Sekunden, die beim Buchen in ganzen Minuten liegen blieben (unter 1 Minute), laufen weiter: `timerStart = jetzt − (pausedSeconds − gebucht × 60)`, höchstens 59 s. So geht die Zeit dort weiter, wo sie stand, statt zurückzuspringen.
- Der Pausezustand liegt in UserDefaults (`pausedUID`, `pausedSeconds`) und überlebt einen Neustart der App. Er wird nicht über iCloud abgeglichen.

### Zeit

Datei `Plan/TimeView.swift` (Swift Charts).
- Segment Heute / Woche / Monat (gemerkt in `timeRange`: 0, 1, 2).
- «Total» gross (40 pt, gerundet, halbfett).
- Woche und Monat: darunter ein Säulendiagramm je Tag (Woche Mo–So, Monat jeder Tag des Monats, Achse beschriftet bei 1, 8, 15, 22, 29). Farbe Glut, abgerundet (Radius 6 bzw. 3), Tage in der Zukunft blass (15 %). Höhe 170 pt. Rasterlinien fein gestrichelt bei halben oder ganzen Stunden, Beschriftung «30 Min», «1 Std».
- Antippen oder Hover auf eine Säule zeigt Tag und Dauer in einem Schild darüber; die anderen Säulen werden blasser.
- «Nach Label» (nur wenn Zeit erfasst): Ring (Donut, innen 62 %) mit dem Total in der Mitte, daneben (iPhone: darunter) die Labels als «@label» mit Farbpunkt und Dauer, absteigend, «Ohne Label» zuletzt in Grau. Farben der Reihe nach: Glut, Sonne, Grau-Blau #9AA3BD, Tinte, dann dieselben blasser (55 %); kein Violett. Zeit einer Aufgabe mit mehreren Labels zählt bei jedem Label (Fusszeile: «Mehrere Labels zählen bei jedem Label. Antippen filtert.»).
- Antippen eines Labels filtert «Nach Aufgabe» auf dieses Label (Ring: andere Teile blass, Mitte zeigt Dauer und Label; im Kopf von «Nach Aufgabe» ein Knopf «@label ⊗» zum Aufheben). Nochmals antippen hebt den Filter auf.
- «Nach Aufgabe»: waagrechte Balken (Glut mit Verlauf, 14 pt hoch, rund), längste zuerst, Titel darüber, Dauer am Balkenende. Leer: «Keine Zeit erfasst.»

### Live Activity «Fokus» (nur iPhone)

- Startet und endet mit der Stoppuhr. Wird nachgeführt bei jedem Start und Stopp sowie beim Öffnen der App.

**Sperrbildschirm:**
- Hintergrund Tinte.
- Ringsymbol (Tinte, Beere, Glut, Sonne).
- «PLAN · JETZT», darunter der Titel.
- Rechts die Zeit in Sonnengelb: Gesamtzeit inklusive früherer Runden, feste Breite 96 pt.
- Fortschrittsbalken zur Schätzung.
- «geschätzt n Min · danach: <nächste Aufgabe>», bei Pause «pausiert».
- Knöpfe: **Erledigt** (Sonne), **Pause/Weiter**, **Später**.

**Dynamic Island:**
- Kompakt: Ringsymbol und Zeit.
- Gross: wie der Sperrbildschirm, kleiner.

**Knöpfe:** laufen über `LiveActivityIntent` im Prozess der App.

| Knopf | Wirkung |
|---|---|
| Erledigt | erledigt die Aufgabe |
| Pause | hält die Uhr an und lässt die Activity mit eingefrorener Zeit stehen |
| Weiter | startet die Uhr neu |
| Später | Mit Datum: auf morgen. Ohne Datum: eine Bahn weiter nach aussen |

- Nie `.fixedSize()` an `Text(timerInterval:)` (Absturz des Renderers).
- Auf Stefans iPhone geprüft (9.12.2026).
- Offen: Stefan hat noch nicht entschieden, ob der Knopf «Später» bleibt.

## 12. Mac und iPad: Orbit

Auch auf Mac und iPad ist der Kreis der Orbit aus Abschnitt 6 (seit 9.12.2026; die frühere Lupe ist entfernt). Unterschiede:

- **Grösse:** Der Himmel wächst mit dem Fenster bis Faktor 2.2 (iPhone 1.6). Titel 13 pt, Zeilenhöhe 19 pt, höchstens 200 pt breit (iPhone 11 / 16 / 150).
- **Kopf-Kapsel** wie auf dem iPhone. Die Werkzeugleiste zeigt im Kreis keinen Bereichs-Umschalter, nur «Neu» und den Import.
- **Klick** auf Planet, Titel oder Sonne öffnet die Details im Inspector rechts.
- **Ziehen mit der Maus:** Maus auf einem Planeten drücken und mehr als 4 pt bewegen hebt ihn sofort an, ohne Warten. Loslassen auf einer anderen Bahn verschiebt die Aufgabe. Stillhalten (0.4 s) geht weiter. Aufgaben mit Datum: Hinweis wie auf dem iPhone.
- **Hover:** Der Planet unter dem Zeiger wird 1.7-mal grösser und leuchtet stärker; sein Titel wird weiss und unterstrichen.
- **Zeit vordrehen:**
  - Drehgeste auf dem Trackpad oder mit zwei Fingern auf dem iPad, wie auf dem iPhone.
  - Zusätzlich ein Schieberegler unter dem Eingabefeld (Uhr-Symbol, 0 bis 168 Std in Stunden-Schritten).
  - «Jetzt» oder die Esc-Taste setzt den Regler zurück.
- **Eingabefeld** höchstens 560 pt breit. Enter schickt ab, ⌘N öffnet «Neu».
- **Aufgabenliste:** gleiche Farbbänder; die Liste nutzt auch auf dem Mac den Stil `plain`.
- Geprüft im iPad-Simulator (iPad Pro 13", hochkant): Orbit, Kopf-Kapsel, Schieberegler, angehobener Planet mit leuchtender Zielbahn. Bilder: `docs/screens/ipad-kreis.png`, `docs/screens/ipad-kreis-ziehen.png`.
- **[ungeprüft]**
  - Mac: Aussehen, Maus-Ziehen, Hover, Drehgeste, Schieberegler, Ziehen in der Aufgabenliste. Die Mac-App baut fehlerfrei, gestartet habe ich sie nicht.
  - iPad: Maus- und Hover-Verhalten sowie das Querformat.
- Bekannt: Im iPad-Simulator (hochkant, Seitenleiste offen) ist die Werkzeugleiste der Detailspalte nicht zu sehen. Das ist schon vor dieser Änderung so; die Ursache ist offen.

## 13. Erinnerungen und Import

### Erinnerungen

- Lokale Mitteilungen für Aufgaben mit Datum und Uhrzeit sowie Termine mit Uhrzeit.
- Wahl: Aus, Zur Zeit, 5/15/30 Min vorher, 1 Std vorher.
- Text: «Jetzt, 14:00» oder «In 15 Min, um 14:00».
- Höchstens die nächsten 60 werden geplant. Jedes Gerät plant selbst neu, bei jeder Änderung und beim Öffnen.

### Import

- «Daten aus Plan (Web) übernehmen …» öffnet eine JSON-Datei (Export der Web-Version, Dokument `coach/state`).
- Übernommen werden Aufgaben, Termine, Zeiteinträge und Ansichten. Gleiche IDs werden übersprungen.

## 14. Designregeln

- **Palette:**

  | Farbe | Hex |
  |---|---|
  | Sonne | #FFC93C |
  | Glut | #E06F35 |
  | Beere | #8E3B66 |
  | Tinte | #1F2A44 |
  | Papier | #F6F1E7 |
  | Grau-Blau (äusserste Bahn) | #9AA3BD |

- Schrift: Systemschrift mit Dynamic Type, Titel in SF Rounded halbfett.
- Native Bausteine von Apple: Listen, Formulare, Blätter, Wischaktionen, Haptik (`sensoryFeedback`). Liquid Glass ab iOS/macOS 26, vorher Material.
- Bahnen und Bänder werden nur durch Farbe und Anordnung unterschieden. Ihre Namen gibt es nur für VoiceOver.
- VoiceOver:
  - Planeten und Titel sind Knöpfe mit Bahn-Hinweis.
  - Farbpunkte heissen Jetzt, Heute, Diese Woche, Später.
  - Die Kopf-Kapsel sagt «Bereich: X», als Wert das Datum, Hinweis «Antippen, um zu Y zu wechseln».
- Bewegung reduzieren: Die Planeten stehen still.

## 15. Feste Regeln von Stefan (9.12.2026)

0. Diese Spezifikation ist immer aktuell (siehe oben).
1. Neue Einträge landen auf der äussersten Bahn und stehen in der Liste zuoberst in diesem Band. Bei Datum oder Zeit gilt die Zeit.
2. Keine sichtbaren Namen für Bahnen und Bänder: nicht im Kreis, nicht als Titel, nicht in Filtern, nicht im Zieh-Hinweis. Nur VoiceOver.
3. Die Kopfzeile im Orbit ist eine zentrierte Glas-Kapsel: Bereich über dem Datum. Antippen schaltet direkt den Bereich um, ohne Menü.
4. Aufgabenliste: volle Farbbänder ohne Titel und Anzahl, halten und ziehen innerhalb und zwischen Bändern.
5. Farbwahl beim Eintrag und in den Details mit vier Punkten. Standard ist aussen, bei Datum ausgegraut.
6. Ich (Claude) baue und prüfe; Stefan testet. Kein Homebrew, kein XcodeGen. Die Mac-App startet Stefan selbst. Commits bleiben lokal, Stefan pusht mit GitHub Desktop. Nur Geprüftes behaupten.

## 16. Windows: Web-App mit iCloud (Ordner `web/`)

Stand 11.12.2026. Plan für Stefans Windows-PC als Web-App, die Edge als App installiert. Sie liest und schreibt **dieselben iCloud-Datensätze** wie iPhone und Mac; es gibt keinen eigenen Server.

**Technik**
- Reines HTML/CSS/JavaScript ohne Build und ohne Fremdbibliotheken, ausser Apples CloudKit JS (`https://cdn.apple-cloudkit.com/ck/2/cloudkit.js`).
- Dateien: `index.html`, `style.css`, `model.js` (Logik aus `Day.swift`, `CirclePane.swift`, `Actions.swift` übertragen: Tage, Kürzel, `radarRho`, `radarAngle` FNV-1a, Bahnen), `codec.js` (Bytes-Felder), `cloud.js` (iCloud), `app.js` (Oberfläche), `config.js` (Container, Umgebung, API-Schlüssel), `manifest.webmanifest`, `sw.js` (leitet nur weiter, speichert nichts), `icon-192.png`, `icon-512.png` (vier Ringe Tinte, Beere, Glut, Sonne auf Papier).
- `config.js`: Container `iCloud.ch.stefanhochuli.plan`, Umgebung `development` (wie die Apps, Abschnitt Sync), `apiToken` aus der CloudKit-Konsole (Tokens & Keys → New API Token). Ohne Schlüssel zeigt die Seite «Noch nicht eingerichtet».
- Anmeldung: Apple-ID über den Knopf von CloudKit JS (`persist: true`). Laut Apple gilt die Anmeldung 30 Minuten, mit «Angemeldet bleiben» 2 Wochen.
- Eigene https-Seite nötig, weil Claude-Artifacts keine fremden Server erreichen dürfen.
- Adresse: GitHub Pages aus dem öffentlichen Repo `plan-web` (Stefan, 11.12.2026), Zweig `claude/project-thread-f82835`: `https://stefanhochuli7.github.io/plan-web/`. `plan-web` ist nur die veröffentlichte Kopie von `web/` (plus `README.md`, `.nojekyll`); Quelle bleibt `plan-app/web`. **[ungeprüft]** Pages noch nicht eingeschaltet.

**Abbildung SwiftData → CloudKit** (Apple: «Reading CloudKit Records for Core Data»)
- Private Datenbank, Zone `com.apple.coredata.cloudkit.zone`, Datensatztyp `CD_PlanTask`, `CD_Appointment`, `CD_TimeEntry`, `CD_SavedView`; Feld `CD_<Eigenschaft>`, dazu `CD_entityName` = Klassenname.
- Typen: String → STRING, Int → INT64, Bool → INT64 (0/1), Double → DOUBLE, Date → TIMESTAMP (ms), `[String]`, `[Step]`, `RepeatRule?` → BYTES.
- Neue Datensätze: Name = neue UUID in Grossbuchstaben.
- Ändern mit `replace` und `recordChangeTag` (ganzer Datensatz; nicht gesetzte Felder werden leer, so lassen sich Datum, Platz usw. löschen). Unbekannte Felder werden unverändert mitgeschickt. Bei Konflikt: Fassung vom Server übernehmen, eigene Änderung nochmals anwenden.
- Bytes-Felder: Der Leser versteht binäre Property-Lists (auch NSKeyedArchiver) und JSON. **Geschrieben** werden Labels, Schritte und Wiederholung nur, wenn alle gelesenen Werte JSON oder alle einfache bplist sind; sonst bleiben diese Felder unverändert und neue Aufgaben bekommen die Bytes eines leeren Werts aus Stefans Daten. Labels und Wiederholung aus der Eingabe bleiben dann im Titel stehen (Hinweis). Die erledigte Kopie einer Wiederholung übernimmt die Bytes des Originals. Nachgewiesen in Stefans Daten (11.12.2026, Anzeige «Technik»): `labels` und `repeatRule` als NSKeyedArchiver-bplist, `steps` als JSON. Darum schreibt die PC-Version diese drei Felder derzeit nicht. Anzeige unter «Technik» unten rechts.
- Abgleich: `fetchRecordZoneChanges` mit Sync-Token beim Start, alle 20 s solange sichtbar, bei Fokus. Zwischenspeicher in `localStorage` (`plan.cloud.development`) nur für schnellen Start. Schreiben 0.5 s nach der letzten Änderung, gebündelt.

**Oberfläche** (wie Mac, Abschnitte Orbit, Aufgaben, Details)
- Links der Orbit (Nachthimmel, immer dunkel), rechts eine Spalte `clamp(320px, 30vw, 420px)` mit Segment «Aufgaben | Erledigt», Suche und Farbbändern; unten Status und «Technik» (zeigt Umgebung, Anzahl Aufgaben/Termine/Zeiten, Aufgaben je Bereich, Format der Bytes-Felder). Die Spalte ist so hoch wie das Fenster, nur die Liste scrollt (behoben 11.12.2026: bei vielen Aufgaben wuchs die Spalte über das Fenster, Liste und «Technik» waren nicht erreichbar). Unter 820 px Breite untereinander.
- Orbit: Werte wie Mac (Bahnradien 62/96/140/184, Sonne 48, Massstab bis 2.2, Stauchung 0.78, Umlaufzeiten, gegenläufig, 70 Sterne Seed 7, höchstens 8/10/14/18 Planeten, Rest «+ n»). Titel 13 px, höchstens 200 px breit; jede Beschriftung behält ihre Seite, solange sie frei ist (ohne Einblenden).
- Maus: Klick öffnet Details; Ziehen > 4 px hebt einen Planeten ohne Datum an (Zielbahn leuchtet, Hinweis «Farbpunkt → Farbpunkt» bzw. ☀︎), Loslassen auf anderer Bahn wechselt die Bahn, auf der Sonne (Abstand < 40 × Massstab) wird die Aufgabe zur Sonne (bisherige: Stoppuhr pausiert, auf Bahn 0). Aufgaben mit Datum: Hinweis «Aufgaben mit Datum wandern von selbst». Hover: Planet 1.7-mal, Titel weiss und unterstrichen.
- Kopf-Kapsel: Bereich über Datum, Klick schaltet Arbeit/Privat. Start-Bereich nach Uhr (werktags 7–18 Uhr Arbeit), danach gemerkt.
- Eingabe «Was geht dir durch den Kopf?» mit ✦, Kürzel wie Abschnitt Kürzel, Farbpunkte beim Fokus, Enter schickt ab, Strg+N setzt den Cursor ins Feld.
- Liste: Bänder in voller Bahnfarbe ohne Titel, Irgendwann darunter. Ziehen (HTML Drag-and-drop) innerhalb und zwischen Bändern und nach Irgendwann wie Mac; `order` im Zielband 0, 1, 2 … Haken, «!!!», Metazeile, @Labels, ⏱ und ◉.
- Details als Leiste rechts (Esc oder «Fertig» schliesst): Titel, Notizen zuklappbar, Farbpunkte, «Als erledigt markieren» / «Wieder öffnen», Stoppuhr (Start, Pause, Weiter, Stopp; Pause in `localStorage`, je Gerät), Priorität, Datum, Uhrzeit, Spätestens, Wiederholung (nur Anzeige), Labels und Schritte (nur Anzeige), Geschätzt, Gebraucht, Nachtragen, Irgendwann / In den Kreis, Verschieben, Nach Arbeit/Privat, Löschen. Termine: Titel, Notizen, Tag, Beginn, Dauer, Bereich, Löschen.
- Hinweis «Erledigt: … Rückgängig» 6 s.
- Fehlt gegenüber Mac: Heute (Tagesplan), Zeit-Auswertung, gespeicherte Ansichten und Filtermenü, neue Termine, Erinnerungen, Zeit-Regler, Bearbeiten von Labels, Schritten und Wiederholung.
- Fehler beim Zeichnen oder in einer Zeile leeren die Ansicht nicht mehr: Sie erscheinen im Status unten und unter «Technik» («Fehler: …»). «Technik» zeigt die Version (`VERSION` in `app.js`, z. B. 2026-12-11.3). `index.html` lädt alle Dateien mit `?v=<n>`, damit nach einer Änderung keine alte Fassung aus dem Zwischenspeicher läuft; bei jeder Änderung `v` und `VERSION` erhöhen.
- Testmodus `?demo`: Beispieldaten nur im Fenster, ohne iCloud.
- Geprüft 11.12.2026 in Chromium (Playwright) mit Testdaten und nachgebildetem CloudKit JS: Zeichnen, Eingabe, Details, Stoppuhr, Ziehen im Orbit (Bahn, Sonne, Datum abgewiesen), Ziehen in der Liste, Erledigt/Rückgängig, Wiederholung, gesendete Felder. **[ungeprüft]** mit echtem iCloud, Anmeldung, Edge-Installation.
