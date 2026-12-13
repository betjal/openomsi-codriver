# Changelog

## 0.1.0 – 2026-12-13

First public version (pre-release: tested in a model of openOMSI's plugin API, not yet in the game).

- Stop announcements by speech synthesis for every map, stop and bus (Windows SAPI, macOS `say`,
  Linux espeak-ng/pico2wave), chime, own recordings, pronunciation file, off per bus
- Passengers by time of day in percent of the map's own amount, schedule per kind of day, editor in the game
- Livery change while driving, list read from the bus's `.cti` files
- Temperature control and gradual preheating
- AI traffic planner by weekday and hour, German public holidays
- Driver statistics per map and date, CSV export
- Developer tools: search, set and watch the bus's variables
- Panels can be moved anywhere; German, English, French, Polish
