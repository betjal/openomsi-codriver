# CoDriver – Fahrerassistent für openOMSI

[English](README.md) · **Deutsch**

![Tests](https://github.com/betjal/openomsi_codriver/actions/workflows/test.yml/badge.svg)

CoDriver bringt die Funktionen der OMSI-2-Erweiterung AUXI nach openOMSI. Es ist ein Lua-Plugin
und nutzt nur die offizielle Plugin-Schnittstelle von openOMSI. Es läuft auf Windows, macOS und Linux.

> CoDriver ist ein inoffizielles, eigenständiges Projekt. Es gehört weder zu openOMSI-org noch zu AUXI,
> Paulwise, Halycon Media oder den Rechteinhabern von OMSI 2 und nutzt keinen Code von AUXI.

## Warum AUXI unter openOMSI nicht läuft

openOMSI ist kein Grafik-Mod für OMSI 2. Es ist eine komplett neu geschriebene Spiel-Engine in Rust,
die nur die Inhalte (Karten, Busse, Fahrpläne) von OMSI 2 lädt. AUXI greift von außen auf den
laufenden Prozess `Omsi.exe` zu. Diesen Prozess gibt es unter openOMSI nicht. Deshalb kann AUXI dort
grundsätzlich nicht funktionieren. Ein Nachbau muss die Plugin-Schnittstelle von openOMSI benutzen,
und genau das macht CoDriver.

## Was wovon abgedeckt wird

| AUXI-Funktion | Unter openOMSI |
| --- | --- |
| Fahrerkamera folgt dem Lenkrad | **schon eingebaut**: Launcher → Einstellungen → Kamera → „Driver's view turns with the steering“ (`steer_look`), dazu Winkel und Reaktionszeit |
| Fahrersitz verstellbar (Höhe, vor/zurück, Sichtfeld) | **schon eingebaut**: Einstellungen → Kamera → Seat forward/back, up/down, right/left, Head pitch, Field of view (pro Bus gespeichert) |
| Spielzeit-Synchronisation | **schon eingebaut**: Einstellungen → „Sync the clock with the real time“ (`time_sync`). Die openOMSI-Uhr läuft zudem auch bei wenig FPS nicht weg |
| Erweitertes Wetter (Tomorrow.io, allmähliche Übergänge) | **schon eingebaut**: Fahren → Tag & Wetter → „Tomorrow.io“ oder „Current weather“ (METAR). Siehe `docs/WEATHER.md` im openOMSI-Repository |
| Frei platzierbare Oberfläche | **CoDriver**: jedes Fenster lässt sich mit der Maus verschieben (Fenster haben die Maus, wenn sie offen sind) |
| Haltestellenansagen per Sprachausgabe, für jede Karte und jeden Bus | **CoDriver** |
| KI-Planer: Verkehr nach Wochentag und Uhrzeit | **CoDriver** (mit deutschen Feiertagen) |
| Fahrgäste in Prozent der Kartenmenge nach Uhrzeit | **CoDriver**: Zeitplan je Tagesart, im Spiel bearbeitbar |
| Lackierung im laufenden Spiel wechseln | **CoDriver**: Liste der Lackierungen des Busses, Wechsel auf Klick |
| Vorheizen | **CoDriver**: allmählich über einstellbare Minuten, auf Knopfdruck oder beim Einsteigen |
| Fahrerstatistik nach Karte und Datum | **CoDriver** (mit CSV-Export) |
| Temperaturregelung (Motor und Innenraum) | **CoDriver** |
| Entwicklerwerkzeuge (Variablen ansehen und ändern) | **CoDriver** (dazu Beobachtungsliste auf dem Bildschirm) |
| Oberfläche in DE/EN/FR/PL | **CoDriver**: Deutsch und Englisch vollständig, Französisch und Polnisch für Ansagen und Hauptfenster |
| BCS-Kompatibilität | **nicht möglich**: BCS liest den Speicher von `Omsi.exe` aus. Für eigene Programme gibt es in openOMSI stattdessen `~/.openomsi/telemetry.json` und UDP (siehe `docs/PLUGINS.md`) |

## Installation

1. Im openOMSI-Launcher unter **Einstellungen → Allgemein** den Schalter **Disable plugins** ausschalten.
2. Unter [Releases](https://github.com/betjal/openomsi_codriver/releases) die neueste `CoDriver-x.y.z.zip`
   herunterladen und in den Ordner `plugins` von openOMSI entpacken (Launcher → **Plugins** → **Plugins folder**).
   Danach liegt dort `plugins/codriver/main.lua`. Alternativ den Ordner `codriver` aus diesem Repository kopieren.
3. Spiel starten. openOMSI fragt einmal in einem eigenen Fenster, ob CoDriver **Vollzugriff** bekommen darf (siehe unten).

## Bedienung

| Taste | Fenster |
| --- | --- |
| **Strg+Umschalt+A** | Hauptfenster: Module ein/aus, Ansage testen, Planer-Anzeige |
| **Strg+Umschalt+S** | Fahrerstatistik |
| **Strg+Umschalt+D** | Entwicklerwerkzeuge |
| **Strg+Umschalt+L** | Lackierung wechseln |
| **Strg+Umschalt+P** | Fahrgast-Zeitplan |
| **Esc → CoDriver** | Hauptfenster über das Pausenmenü |

Die Tasten lassen sich oben in `main.lua` ändern. Alle Einstellungen gibt es im Spiel (Hauptfenster → Einstellungen)
und im Launcher unter **Plugins → Installed → CoDriver → Settings**.

## Haltestellenansagen

Nach der Abfahrt an einer Haltestelle ertönt ein Gong. Danach sagt CoDriver „Nächster Halt: …“ an, an der letzten
Haltestelle mit „Endstation“. Wer möchte, kann zusätzlich bei Fahrtbeginn Linie und Ziel ansagen lassen und den
Haltestellennamen bei der Ankunft. Die Ansagen für die ganze Fahrt werden bei Fahrtbeginn im Hintergrund erzeugt und
in `data/tts/` gespeichert. Danach gibt es keine Wartezeit mehr.

**Sprachausgabe und Vollzugriff:** Die Sprachausgabe nutzt die Stimmen des Betriebssystems: unter Windows SAPI
(über PowerShell), unter macOS `say`, unter Linux `espeak-ng`, `espeak` oder `pico2wave`. Um diese Programme starten
zu dürfen, braucht ein Plugin in openOMSI Vollzugriff. Den erteilt nur der Spieler, gebunden an genau diesen
Programmcode. Ändert sich der Code, fragt openOMSI erneut. CoDriver nutzt den Vollzugriff ausschließlich für die
Sprachausgabe. Haltestellennamen werden dabei nie als Befehl ausgeführt: Unter Windows gehen sie als
Umgebungsvariable an PowerShell, unter macOS und Linux als einzelne Argumente.

**Ohne Vollzugriff** läuft alles andere normal. Bei Ansagen spielt CoDriver dann nur den Gong und eigene Aufnahmen ab:

- Eigene Aufnahmen: `data/stops/<Haltestellenname>.wav` (zum Beispiel `data/stops/Rathaus Spandau.wav`).
  Eigene Aufnahmen gehen immer vor, auch mit Vollzugriff.
- CoDriver schreibt jede Haltestelle ohne Ansage in `data/missing_stops.txt`. Unter Windows erzeugt
  [`tools/ansagen-erzeugen.ps1`](tools/ansagen-erzeugen.ps1) daraus einmalig alle WAV-Dateien: das Skript in den
  Ordner `plugins/codriver` legen, dann Rechtsklick → „Mit PowerShell ausführen“.

**Aussprache:** In `data/aussprache.txt` steht pro Zeile, wie ein Name gesprochen werden soll, zum Beispiel
`Hbf = Hauptbahnhof` oder `S+U Zoo = S- und U-Bahnhof Zoologischer Garten`. Übliche Abkürzungen (Hbf, Bf, Str., Pl.,
ZOB) und Steig-Angaben wie `[2]` erledigt CoDriver selbst. Nach einer Änderung der Aussprache oder Stimme die
Dateien in `data/tts/` löschen, damit sie neu erzeugt werden.

**Busse mit eigenen Ansagen:** Im Hauptfenster „Ansagen für diesen Bus aus“ anhaken. Das gilt dann nur für diesen Bus.

**Stimmen:** Unter Windows heißt die deutsche Stimme meist „Hedda“ oder „Katja“. Weitere Stimmen gibt es in den
Windows-Einstellungen → Zeit und Sprache → Sprache → Sprachpaket mit „Sprachausgabe“. Den Namen (oder einen Teil
davon) in der Einstellung „Stimme“ eintragen.

## Lackierung wechseln

**Strg+Umschalt+L** (oder Hauptfenster → Lackierung) zeigt alle Lackierungen des Busses, den du gerade fährst. Ein Klick
lädt den Bus in dieser Lackierung neu. Er steht danach an derselben Stelle. Das ist dasselbe, was openOMSI beim
Buswechsel im Menü tut: Der Bus wird neu aufgebaut, Motor und Zustand können also zurückgesetzt sein.

- Die Liste liest CoDriver wie openOMSI aus den Dateien des Busses: `.bus` → Modell-`.cfg` → `[CTC]`-Ordner → `[item]`
  in den `.cti`-Dateien. Groß- und Kleinschreibung der Pfade spielt keine Rolle, Umlaute in alten OMSI-Dateien
  (Windows-1252) werden richtig gelesen.
- Dafür braucht CoDriver Vollzugriff. Ohne ihn tippt man den Namen der Lackierung ins Feld und drückt Enter.
- Liegt OMSI 2 nicht dort, wo openOMSI gestartet wird, oder sind Repaints als Mod in einem anderen Ordner installiert:
  den Ordner in der Einstellung „OMSI-2-Ordner für Lackierungen“ eintragen (mehrere mit `;` trennen).
- Im Mehrspielermodus legt openOMSI die Lackierung vor dem Einsetzen fest. Dort geht der Wechsel nicht.
- `bus.change` ist in openOMSI noch als „unreleased“ markiert. Fehlt es, sagt CoDriver das an.

## Fahrgäste nach Uhrzeit (Prozent der Kartenmenge)

Die Fahrgast-Einstellung von openOMSI ist relativ zur Karte: **100 % bedeuten genau so viele Fahrgäste, wie die
OMSI-Dateien der Karte zu dieser Uhrzeit vorsehen.** Das umfasst die Tageskurve `[trafficdensity_passenger]` in der
`global.cfg` und die Angaben der Haltestellen. Möglich sind 0 bis 300 %.

**Strg+Umschalt+P** öffnet den Zeitplan:

- Pro Tagesart (Werktag, Samstag, Sonn- und Feiertag) gibt es bis zu 16 Zeilen „ab Uhrzeit → Prozent“.
  Prozent stellst du mit dem Schieberegler ein. Uhrzeit eintippen (`06:30`, `6:30` oder `630`) und Enter drücken,
  dann wird neu sortiert.
- Zwischen zwei Zeilen geht der Wert fließend über. Mit „Stufenweise“ gilt er bis zur nächsten Zeile.
- „Auf alle Tage“ überträgt den Plan auf die anderen Tagesarten. „Standard“ setzt die gewählte Tagesart zurück.
- Das Diagramm zeigt den Verlauf über 24 Stunden.
- Eingeschaltet wird der Plan im Hauptfenster („Fahrgäste nach Zeitplan“). Beim Ausschalten und beim Spielende
  stellt CoDriver deinen eigenen Wert wieder her. Im Mehrspielermodus bestimmt der Host.

## KI-Planer (Verkehr)

Einmal pro Spielminute stellt der Planer den Verkehr (wie den Regler im Spielmenü, 0 bis 500 Autos) nach Tagesart und
Uhrzeit ein. Grundlage ist das Spieldatum: Werktag, Samstag oder Sonn- und Feiertag.
Die bundesweiten Feiertage einschließlich Ostern, Himmelfahrt und Pfingsten berechnet CoDriver selbst.

- Das Verkehrsprofil steht in `profile.lua`: 24 Werte pro Tagesart, 1.0 entspricht dem Grundwert. Nach dem Speichern
  lädt das Spiel die Änderung innerhalb einer Sekunde.
- Der Grundwert ist der Wert beim Einschalten. Alternativ lässt er sich in den Einstellungen fest vorgeben.
  Wer den Verkehrsregler im Spielmenü verschiebt, setzt damit einen neuen Grundwert.
- Beim Ausschalten und beim Spielende stellt CoDriver die ursprünglichen Werte wieder her.
- Im Mehrspielermodus regelt der Host den Verkehr. Dort tut der Planer nichts.

## Fahrerstatistik

Gezählt werden: Kilometer, Fahrzeit, beendete Fahrten, bediente Haltestellen (Türen wurden geöffnet), nicht bediente
Haltestellen (durchgefahren oder übersprungen), Abfahrten zu früh, pünktlich und verspätet (Grenzen einstellbar,
Standard: 60 s zu früh, 180 s zu spät), Fahrgäste, Fahrscheine, Umsatz, Unfälle und die durchschnittliche
Fahrbewertung. Alles ist nach Karte und Datum aufgeteilt. Die Daten liegen in `data/stats.json`. „CSV exportieren“ legt
`data/statistik_<Datum>.csv` an, die sich direkt in Excel öffnen lässt (Semikolon, Dezimalkomma).

## Temperaturregelung

Die Innenraumtemperatur (`Cabinair_Temp`) gibt es in jedem Bus. Für die Motortemperatur sucht CoDriver die üblichen
Variablennamen der OMSI-Busse (zum Beispiel engine_temperature, coolant, water_temp oder Kühlwasser). Variablen
anderer Namen trägt man in der Einstellung „Weitere Variablen“ ein, etwa `oil_temp=90; ret_temp=60`.
Es gibt drei Arten:

- **Einmal beim Einsteigen** (Standard): Der Bus ist sofort betriebswarm, danach rechnet seine eigene Simulation weiter.
- **Dauerhaft halten**: CoDriver setzt die Werte jede Sekunde neu.
- **Beim Einsteigen vorheizen**: wie eine Standheizung. Motor und Innenraum steigen von der aktuellen Temperatur
  gleichmäßig auf die Zielwerte, in der eingestellten Vorheizdauer (Standard: 10 Spielminuten).

Unabhängig davon gibt es im Hauptfenster die Knöpfe **Jetzt temperieren** (sofort) und **Vorheizen** (allmählich,
mit Fortschrittsbalken).

Welche Variablen ein Bus hat, zeigen die Entwicklerwerkzeuge (Filter „temp“).

## Entwicklerwerkzeuge

Das Fenster zeigt alle Zahlen- und Textvariablen des Busses und die Systemvariablen, durchsuchbar und seitenweise.
Ins Feld „Setzen“ schreibt man `Name = Wert` und drückt Enter. Ins Feld „Beobachten“ kommen ein oder mehrere Namen.
Sie erscheinen dann live in einem kleinen, verschiebbaren Fenster.

## Aufbau des Repositorys

```
codriver/                    das Plugin (dieser Ordner kommt nach openOMSI/plugins/)
  main.lua                   Start, Einstellungen, Fenster, Tasten
  announce.lua, tts.lua      Haltestellenansagen, Sprachausgabe (Windows, macOS, Linux)
  pax.lua                    Fahrgäste in Prozent der Kartenmenge nach Uhrzeit
  livery.lua                 Lackierung wechseln
  planner.lua, profile.lua   Verkehrsplaner, Feiertage, Verkehrsprofile (zum Anpassen)
  stats.lua                  Fahrerstatistik
  climate.lua                Temperaturregelung und Vorheizen
  devtools.lua               Entwicklerwerkzeuge
  i18n.lua                   Texte DE/EN/FR/PL
  sounds/gong.wav            Gong (mit tools/make_gong.py erzeugt)
  plugin.json                Angaben für den Plugin-Katalog von openOMSI
  data/                      legt das Plugin beim Spielen an (nicht im Repository)
tools/
  ansagen-erzeugen.ps1       Ansagen ohne Vollzugriff erzeugen (Windows)
  make_gong.py               erzeugt sounds/gong.wav
tests/
  mock.lua, run_test.py      nachgebildete openOMSI-Schnittstelle und eine komplette Testfahrt
```

## Stand und Grenzen

- **Vorabversion.** Entwickelt gegen openOMSI 0.3 (Plugin-API mit `ui.version` 8). In einem echten openOMSI ist
  CoDriver noch nicht gelaufen. Rückmeldungen und Fehlerberichte sind sehr willkommen, am besten mit dem
  Ausschnitt aus `~/.openomsi/game.log` (Zeilen mit `[lua codriver]`).
- Fehler im Spiel landen in `game.log` und werden auf dem Bildschirm angezeigt. Nach 10 Fehlern schaltet openOMSI
  ein Plugin ab.
- Einige verwendete Funktionen (`system.*`, `fs.*`, `bus.change`) sind in openOMSI als „unreleased“ markiert.
  CoDriver fragt sie vorher ab. Fehlen sie, laufen Sprachausgabe und Lackierungswechsel eingeschränkt.

## Mitmachen und testen

Die Tests spielen eine komplette Fahrt in einer nachgebildeten openOMSI-Schnittstelle durch. Jeder Funktionsname
wird dabei mit dem offiziellen Verzeichnis `docs/plugin-api.json` von openOMSI abgeglichen.

```
pip install lupa
python tests/run_test.py windows full     # oder macos / linux, und "none" für ohne Vollzugriff
```

Bei jedem Push laufen sie automatisch als GitHub Action.

## Lizenz

MIT, siehe [`LICENSE`](LICENSE). OMSI und OMSI 2 sind Marken ihrer Inhaber, openOMSI ist ein Projekt von
openOMSI-org. CoDriver ist mit keinem davon verbunden.
