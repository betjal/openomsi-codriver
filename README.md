# CoDriver – driver assistant for openOMSI

**English** · [Deutsch](README.de.md)

![Tests](https://github.com/betjal/openomsi-codriver/actions/workflows/test.yml/badge.svg)

CoDriver is a Lua plugin for [openOMSI](https://github.com/openOMSI-org/openOMSI). It adds stop announcements by
speech synthesis for every map and bus, passengers by time of day, livery changes while driving, preheating, a
traffic planner, driver statistics and developer tools. It uses only openOMSI's official plugin API and runs on
Windows, macOS and Linux.

> CoDriver is an unofficial, independent project. It is not part of openOMSI-org and not affiliated with AUXI,
> Paulwise, Halycon Media or the owners of OMSI 2, and it contains no code of theirs.

## Why not just use AUXI?

AUXI is a commercial add-on for OMSI 2. It works on the running `Omsi.exe` process from outside. openOMSI is not a
graphics mod for OMSI 2 but a new engine written in Rust that only loads OMSI 2's content (maps, buses, timetables).
There is no `Omsi.exe` to attach to, so AUXI cannot work there. CoDriver gives openOMSI players similar features
through openOMSI's own plugin API.

## What is covered where

| Feature | In openOMSI |
| --- | --- |
| Driver camera follows the steering | **built in**: launcher → Settings → Camera → *Driver's view turns with the steering* (`steer_look`) |
| Adjustable seat and field of view | **built in**: Settings → Camera → seat position, head pitch, field of view (kept per bus) |
| Game clock in sync | **built in**: *Sync the clock with the real time* (`time_sync`) |
| Live weather (Tomorrow.io, METAR) | **built in**: Drive → Day & weather |
| Stop announcements by speech for every map, stop and bus | **CoDriver** |
| Passengers in percent of the map's own amount, by time of day | **CoDriver**, schedule per kind of day, edited in the game |
| Change the livery while driving | **CoDriver**, list read from the bus's files |
| Preheating, temperature control | **CoDriver** |
| AI traffic by weekday and hour | **CoDriver**, with German public holidays |
| Driver statistics per map and date | **CoDriver**, CSV export |
| Developer tools (bus variables) | **CoDriver**, search, set, watch list |
| Freely placed interface | **CoDriver**: every window can be dragged |
| Languages | German and English complete; French and Polish for announcements and the main window |

## Installation

1. In the openOMSI launcher, open **Settings → General** and switch off **Disable plugins**.
2. Download the latest `CoDriver-x.y.z.zip` from [Releases](https://github.com/betjal/openomsi-codriver/releases)
   and unpack it into openOMSI's `plugins` folder (launcher → **Plugins** → **Plugins folder**), so that
   `plugins/codriver/main.lua` exists. Or copy the `codriver` folder of this repository there.
3. Start the game. openOMSI asks once, in its own window, whether CoDriver may have **full access** (see below).

## Keys

| Key | Window |
| --- | --- |
| **Ctrl+Shift+A** | main window: modules on/off, test announcement, preheat, planner |
| **Ctrl+Shift+S** | driver statistics |
| **Ctrl+Shift+P** | passenger schedule |
| **Ctrl+Shift+L** | change livery |
| **Ctrl+Shift+D** | developer tools |
| **Esc → CoDriver** | main window from the pause menu |

The keys can be changed at the top of `main.lua`. Every setting is in the game (main window → Settings) and in the
launcher under **Plugins → Installed → CoDriver → Settings**.

## Full access

openOMSI keeps plugins in a sandbox. CoDriver asks for full access for two things only: starting the system's speech
engine (Windows SAPI through PowerShell, macOS `say`, Linux `espeak-ng`/`espeak`/`pico2wave`) and reading the bus's
files for the list of liveries. Only the player can give it, bound to this exact code; if the code changes, openOMSI
asks again. Stop names never become part of a command: on Windows they reach PowerShell as an environment variable,
on macOS and Linux as separate arguments.

Without full access everything else works. Announcements then play the chime and your own recordings only, and a
livery is chosen by typing its name.

## Stop announcements

After the bus leaves a stop: a chime, then "Next stop: …", with "final stop" at the end of the trip. Optional: line
and destination at the start of a trip, and the stop's name on arrival. The whole trip's announcements are made in
the background when the trip starts and kept in `data/tts/`.

- **Own recordings** in `data/stops/<stop name>.wav` always come first.
- Stops without a sound are listed in `data/missing_stops.txt`. On Windows,
  [`tools/ansagen-erzeugen.ps1`](tools/ansagen-erzeugen.ps1) turns that list into WAV files once (put it into
  `plugins/codriver`, right-click → *Run with PowerShell*; options `-Sprache en-GB -Vorlage "Next stop: {0}."`).
- **Pronunciation:** `data/aussprache.txt`, one line each, e.g. `Hbf = Hauptbahnhof`. Common abbreviations and
  platform tails such as `[2]` are handled already. After changing pronunciation or voice, delete `data/tts/`.
- **Buses with their own announcements:** tick *Announcements off for this bus* in the main window.
- **Voices:** enter (part of) a voice's name in the *Voice* setting; empty picks one matching the language.

## Passengers by time of day

openOMSI's passenger setting is relative to the map: **100 % is exactly the number of passengers the map's OMSI files
give at that hour** (the `[trafficdensity_passenger]` curve in `global.cfg` and the stops' own numbers), up to 300 %.
The schedule (Ctrl+Shift+P) has up to 16 rows "from 06:30 → 120 %" per weekday, Saturday and Sunday/holiday,
blended smoothly or in steps, with a 24-hour chart, *To all days* and *Default*. Switching it off gives your own
setting back.

## Livery

Ctrl+Shift+L lists the liveries of the bus you drive, read as openOMSI does (`.bus` → model `.cfg` → `[CTC]` folder →
`[item]` lines of the `.cti` files; any letter case, Windows-1252 umlauts). A click loads the bus again in that
livery where it stands, the same as openOMSI's vehicle menu does, so its state may be reset. If OMSI 2 or your
repaint mods are elsewhere, add the folders in the setting *OMSI 2 folder for liveries* (separated by `;`). Not
available in multiplayer, where the livery is chosen before the bus is placed.

## Temperature and preheating

`Cabinair_Temp` is in every bus; for the engine CoDriver looks for the usual OMSI names (engine temperature, coolant,
water temperature). Other variables: setting *More variables*, e.g. `oil_temp=90; ret_temp=60`. Modes: once when
boarding, hold permanently, or **preheat when boarding**, rising evenly to the targets over the preheating time
(default 10 game minutes). The main window also has *Set temperatures now* and *Preheat* buttons.

## Traffic planner

Once a game minute the planner sets the AI traffic (the game menu's slider, 0 to 500 cars) from `profile.lua`: 24
factors per kind of day, by the game's date, with Germany's public holidays including Easter, Ascension and Whit
Monday. Moving the slider in the game menu sets a new base. Switching off restores your value. Not in multiplayer.

## Driver statistics

Kilometres, driving time, trips, stops served and not served, departures early, on time and late (limits adjustable),
passengers, tickets, turnover, crashes and the average driving rating, per map and date, in `data/stats.json`.
*Export CSV* writes a file Excel opens directly.

## Developer tools

All number and string variables of the bus and the system variables, searchable and paged. Type `name = value`
and press Enter to set one; add names to the watch list to see them live in a small window.

## Repository layout

```
codriver/      the plugin (this folder goes into openOMSI/plugins/)
tools/         ansagen-erzeugen.ps1 (announcements without full access), make_gong.py
tests/         mock.lua (a model of openOMSI's plugin API) and run_test.py (a whole trip)
```

## Status

**Pre-release.** Built against openOMSI 0.3 (plugin API with `ui.version` 8) and tested in a model of the API, not
yet in the game. Reports are very welcome. Please include the lines with `[lua codriver]` from
`~/.openomsi/game.log`. Some functions used (`system.*`, `fs.*`, `bus.change`) are marked unreleased in openOMSI.
CoDriver checks for them first, and speech and livery change are limited where they are missing.

## Development

The tests drive a whole trip and check every `omsi.*` name against openOMSI's official registry
(`docs/plugin-api.json`, fetched on the first run):

```
pip install lupa
python tests/run_test.py windows full     # or macos / linux; "none" for without full access
```

They run as a GitHub Action on every push. Pull requests are welcome.

## Licence

MIT, see [`LICENSE`](LICENSE). OMSI and OMSI 2 are trademarks of their owners; openOMSI is a project of openOMSI-org.
CoDriver is affiliated with none of them.
