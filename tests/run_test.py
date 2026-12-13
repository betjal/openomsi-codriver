"""Drives CoDriver through a whole trip in a small model of openOMSI's plugin API.

    python tests/run_test.py [windows|macos|linux] [full|none]

Every omsi.* name the plugin uses must exist in openOMSI's registry (docs/plugin-api.json of
openOMSI-org/openOMSI). Set OPENOMSI_API_JSON to that file, or it is fetched once into tests/.
Needs: pip install lupa
"""
import json, os, shutil, sys, tempfile, urllib.request
from lupa import lua54

HERE = os.path.dirname(os.path.abspath(__file__))
PLUGIN = os.path.join(os.path.dirname(HERE), "codriver")
API_URL = "https://raw.githubusercontent.com/openOMSI-org/openOMSI/main/docs/plugin-api.json"
API = os.environ.get("OPENOMSI_API_JSON") or os.path.join(HERE, "plugin-api.json")
if not os.path.exists(API):
    print("fetching", API_URL)
    urllib.request.urlretrieve(API_URL, API)
WORK = os.path.join(tempfile.gettempdir(), "codriver_test")
OS = sys.argv[1] if len(sys.argv) > 1 else "windows"
FULL = (sys.argv[2] if len(sys.argv) > 2 else "full") == "full"
shutil.rmtree(WORK, ignore_errors=True)
os.makedirs(WORK)
# the plugin's data folder is inside the plugin folder: copy plugin to a temp place
TMP_PLUGIN = WORK + "/plugin"
shutil.copytree(PLUGIN, TMP_PLUGIN)
DATA = TMP_PLUGIN + "/data"
os.makedirs(DATA, exist_ok=True)

OMSI = WORK + "/OMSI 2"
os.makedirs(OMSI + "/Vehicles/MAN_NL202/Model", exist_ok=True)
os.makedirs(OMSI + "/Vehicles/MAN_NL202/Texture/Repaints", exist_ok=True)
open(OMSI + "/Vehicles/MAN_NL202/MAN_NL202.bus", "w").write("[friendlyname]\nMAN NL202\n\n[model]\nmodel\\model_NL202.cfg\n")
open(OMSI + "/Vehicles/MAN_NL202/Model/model_NL202.cfg", "w").write("[CTC]\nColorScheme\nTexture\\repaints\n12\n")
open(OMSI + "/Vehicles/MAN_NL202/Texture/Repaints/BVG.cti", "wb").write("[item]\nBVG Gelb\nNL202_aussen\nbvg.dds\n\n[item]\nBVG Gelb\nNL202_innen\nbvg_i.dds\n".encode())
open(OMSI + "/Vehicles/MAN_NL202/Texture/Repaints/Spree.cti", "wb").write("[item]\nSpreewälder Reisen\nNL202_aussen\nspree.dds\n".encode("cp1252"))
reg = json.load(open(API, encoding="utf-8"))
L = lua54.LuaRuntime(unpack_returned_tuples=True)
REG = L.table_from({f["name"]: True for f in reg["functions"]})
EV = L.table_from({e["name"]: True for e in reg["events"]})
L.execute(f'package.path = "{TMP_PLUGIN}/?.lua;" .. package.path')
G = L.globals()
G.py_exists = lambda p: os.path.exists(p)
G.py_isdir = lambda p: os.path.isdir(p)
G.py_list = lambda p: L.table_from(sorted(os.listdir(p)) if os.path.isdir(p) else [])
mock = L.eval("function(src, ...) return load(src, 'mock')(...) end")
W = mock(open(os.path.join(HERE, "mock.lua"), encoding="utf-8").read(), REG, EV, DATA, TMP_PLUGIN)
W.os = OS
W.omsi_root = OMSI
W.full = FULL

def run(code):
    return L.execute(code)

ok = True
def check(cond, msg):
    global ok
    print(("  ok   " if cond else "  FAIL ") + msg)
    if not cond: ok = False

# start the plugin
run(f'dofile("{TMP_PLUGIN}/main.lua")')
run('W.emit("start")')
print("log:", list(W.log.values()))
check(W.menu == "CoDriver", "pause menu line")

run('W.emit("vehicle", "MAN NL202")')
run('W.emit("duty_start", "5", "1")')
run('W.emit("trip_start", 1, "5-1", "Hbf")')
run('W.advance(8)')
cmds = W.commands
n_cmds = len(cmds) if cmds else 0
print("speech jobs made:", n_cmds)
if FULL:
    check(n_cmds >= 3, "whole trip prepared in background")
    c1 = cmds[1]
    texts = [cmds[i].text for i in range(1, n_cmds + 1)]
    print("  engine calls:", W.calls, "engine:", cmds[1].cmd)
    print("  texts:", texts)
    check(any("Markt." in x for x in texts), "platform tail [2] removed")
    check(any("Hauptbahnhof. Endstation" in x for x in texts), "Hbf spoken as Hauptbahnhof, final stop text")
    check(not any("Bahnhofstr" in x for x in texts), "passing stop (stops=false) not announced")
    if OS == "windows":
        check(c1.cmd == "powershell" and c1.culture == "de-DE" and W.calls == 1, "one PowerShell call for the whole trip, de-DE")

# drive: depart stop 1 -> next is 2
W.speed = 30
run('W.atstop = false; W.emit("stop_depart", "Rathaus", 11, 1, 20); W.next = 2; W.emit("next_stop", "Markt [2]", "Rathaus")')
run('W.advance(6)')
snd = [W.sounds[i].file for i in range(1, len(W.sounds) + 1)]
print("  sounds:", snd)
if FULL:
    check(snd[:2] == ["sounds/gong.wav", snd[1] if len(snd) > 1 else None] and len(snd) >= 2 and snd[1].startswith("data/tts/de_"), "gong then speech after departure")
else:
    check(snd == ["sounds/gong.wav"], "without full access: only the chime, no speech")

# own recording wins
os.makedirs(DATA + "/stops", exist_ok=True)
open(DATA + "/stops/Schillerplatz.wav", "wb").write(b"RIFF")
# arrive at 2, open doors, leave late
run('W.atstop = true; W.emit("stop_arrive", "Markt [2]", 12, 2, 250); W.vars.door_0 = 1; W.emit("doors", true)')
run('W.advance(10)')
run('W.vars.door_0 = 0; W.emit("doors", false); W.emit("passenger_board", 4, 12); W.emit("ticket_sold", "Einzel", 2.9)')
run('W.atstop = false; W.emit("stop_depart", "Markt [2]", 12, 2, 250); W.next = 4; W.emit("next_stop", "Schillerplatz", "Markt [2]")')
run('W.advance(6)')
snd = [W.sounds[i].file for i in range(1, len(W.sounds) + 1)]
check(snd[-1] == "data/stops/Schillerplatz.wav", "own recording data/stops/<name>.wav is played")
# pass stop 4 without doors
run('W.atstop = true; W.emit("stop_arrive", "Schillerplatz", 14, 4, -90)')
run('W.atstop = false; W.emit("stop_depart", "Schillerplatz", 14, 4, -90); W.next = 5; W.emit("next_stop", "Hbf", "Schillerplatz")')
run('W.advance(6)')
run('W.atstop = true; W.emit("stop_arrive", "Hbf", 15, 5, -100); W.vars.door_0 = 1; W.emit("doors", true)')
run('W.atstop = false; W.emit("stop_depart", "Hbf", 15, 5, -100); W.next = 6')
run('W.emit("trip_done", 1, "arrived", 92, 88, 100)')
run('W.advance(61)')

stats = json.loads(open(DATA + "/stats.json").read()) if os.path.exists(DATA + "/stats.json") else None
check(stats is not None, "stats.json written")
if stats:
    day = list(stats["days"].values())[0]["Grundorf"]
    print("  stats:", {k: round(v, 2) for k, v in day.items()})
    check(day["stops"] == 2 and day["unserved"] == 1, "2 stops served, 1 not served")
    check(day["late"] == 1 and day["early"] == 1, "one late (250 s), one early (-100 s)")
    check(day["pax"] == 4 and abs(day["money"] - 2.9) < 1e-9 and day["tickets"] == 1, "passengers, tickets, turnover")
    check(day["km"] > 0.3, "kilometres counted")
    check(day["trips"] == 1 and day["rating_n"] == 1, "trip and rating")

# planner: on, clock 07:xx weekday -> factor 1.3ish
run('W.cars = 100; W.people = 1.0')
run('W.hotkeys["Ctrl+Shift+KeyA"]()')
check(W.panels.hub is not None and W.focus == True, "hub opens with Ctrl+Shift+A, takes the mouse")
run('W.emit("ui_change", "hub", "planner_on", true)')
run('W.advance(65, 0.5)')
print("  planner: cars", W.cars, "people", W.people, "clock", W.clock / 3600)
check(W.cars > 115, "weekday morning: more cars than base")
check(W.people == 1.0, "traffic planner leaves passengers alone")
# player moves slider -> new base
run('W.cars = 60')
run('W.advance(60, 0.5)')
print("  after player slider 60 -> cars", W.cars)
check(55 <= W.cars <= 65, "player's slider becomes the new base")
run('W.emit("ui_change", "hub", "planner_on", false)')
check(W.cars == 100, "switching off gives the player's original traffic back")
# Sunday + holiday
run('W.date = {year=2026, month=12, day=25, weekday=5}')
run('local p = require("planner"); W.dt = p.day_type(W.date)')
check(W.dt == "sunday", "Christmas Day counts as Sunday")
run('local p = require("planner"); W.e = p.is_holiday(2027, 3, 26) and p.is_holiday(2027, 3, 29) and p.is_holiday(2027, 5, 6) and not p.is_holiday(2027, 3, 27)')
check(W.e == True, "Easter 2027: Good Friday, Easter Monday, Ascension right")

# climate
run('W.emit("ui_change", "hub", "climate_on", true)')
print("  vars:", W.vars.Cabinair_Temp, W.vars.engine_temperature)
check(W.vars.Cabinair_Temp == 21 and W.vars.engine_temperature == 85, "temperatures set (cabin 21, engine 85)")

# stats panel + export
run('W.hotkeys["Ctrl+Shift+KeyS"]()')
for tabn in (1, 2, 3, 4):
    run(f'W.emit("ui_change", "stats", "tab", {tabn})')
check(W.panels.stats is not None, "stats panel draws all four tabs")
run('W.emit("ui_click", "stats", "export")')
csv = [f for f in os.listdir(DATA) if f.endswith(".csv")]
check(len(csv) == 1, "CSV export")
if csv: print("  csv:", open(DATA + "/" + csv[0], encoding="utf-8-sig").read().strip().splitlines()[-1])

# dev tools
run('W.hotkeys["Ctrl+Shift+KeyD"]()')
run('W.emit("ui_change", "dev", "filter", "temp")')
run('W.values = { set = "door_0 = 1" }; W.emit("ui_click", "dev", "set")')
check(W.vars.door_0 == 1, "dev tools set a variable")
run('W.values = { watch = "Velocity, Cabinair_Temp" }; W.emit("ui_click", "dev", "watch")')
run('W.advance(1)')
check(W.panels.watch is not None, "watch list on screen")

# passengers: percent of the map, 07:xx on a weekday (06:30 110 % -> 07:30 150 %)
run('W.date = {year=2026, month=12, day=14, weekday=1}; W.clock = 7 * 3600 + 120; W.people = 1.0')
run('W.emit("ui_change", "hub", "pax_on", true)')
run('W.advance(1)')
print("  pax at 07:02:", W.people)
check(abs(W.people - 1.31) < 0.011, "07:02 weekday: 131 % of the map's passengers (blended)")
run('W.hotkeys["Ctrl+Shift+KeyP"]()')
check(W.panels.pax is not None, "passenger editor opens with Ctrl+Shift+P")
run('W.emit("ui_change", "pax", "steps", true)')
run('W.advance(60)')
check(abs(W.people - 1.10) < 0.001, "in steps: 110 % until 07:30")
run('W.emit("ui_change", "pax", "p_3", 200)')   # 06:30 row -> 200 %
run('W.advance(60)')
check(abs(W.people - 2.0) < 0.001, "slider in the editor takes effect at the next minute (200 %)")
run('W.emit("ui_change", "pax", "t_3", "07:10"); W.emit("ui_click", "pax", "t_3")')
run('local p = require("pax"); local l = p._sched().weekday; W.order = l[3].m .. "," .. l[4].m')
print("  order after editing time:", W.order)
run('W.advance(60)')
check(abs(W.people - 0.40) < 0.001, "06:30 row moved to 07:10: at 07:04 the 05:00 row (40 %) applies")
run('W.emit("ui_click", "pax", "add"); W.emit("ui_click", "pax", "del_1")')
run('W.emit("ui_change", "pax", "kind", 3); W.emit("ui_click", "pax", "reset"); W.emit("ui_click", "pax", "copy")')
check(W.panels.pax is not None, "add, delete, reset and copy draw the editor again")
run('local p = require("pax"); W.pt = p._parse_time("7:05") .. "/" .. tostring(p._parse_time("25:00")) .. "/" .. p._parse_time("1830")')
check(W.pt == "425/nil/1110", "times as 7:05, 1830; 25:00 refused")
run('W.emit("ui_change", "hub", "pax_on", false)')
check(W.people == 1.0, "switching off gives the player's passenger setting back")

# livery: list read from the bus's files, then bus.change in that paint
run('W.hotkeys["Ctrl+Shift+KeyL"]()')
names = [W.panels.livery.children[i].text for i in range(1, len(W.panels.livery.children) + 1) if W.panels.livery.children[i].type == "button" and W.panels.livery.children[i].id.startswith("paint_")]
print("  liveries:", names)
check(names == ["BVG Gelb", "Spreewälder Reisen"] if FULL else names == [], "liveries from .cti (case-insensitive paths, Windows-1252)")
if FULL:
    run('W.emit("ui_click", "livery", "paint_2")')
    check(W.changed and W.changed.paint == "Spreewälder Reisen" and W.changed.file.endswith("MAN_NL202.bus"), "bus.change with the paint's name")
run('W.values = { name = "  Eigene Lackierung " }; W.emit("ui_click", "livery", "name")')
check(W.changed and W.changed.paint == "Eigene Lackierung", "a typed name works too (without full access)")

# preheating: 2 game minutes from cold to the targets
run('W.vars.Cabinair_Temp = -5; W.vars.engine_temperature = -5')
run('W.settings.preheat_min = 2; W.emit("setting", "preheat_min", 2)')
run('W.emit("ui_click", "hub", "preheat")')
run('W.advance(60, 1)')
print("  after 1 of 2 min:", W.vars.Cabinair_Temp, W.vars.engine_temperature)
check(7 < W.vars.Cabinair_Temp < 9 and 39 < W.vars.engine_temperature < 41, "halfway after half the time")
run('W.advance(125, 1)')
check(W.vars.Cabinair_Temp == 21 and W.vars.engine_temperature == 85, "targets reached")
check(any("vorgeheizt" in str(x) for x in W.toasts.values()), "message when preheated")

# language switch
run('W.emit("setting", "language", "English")')
run('W.advance(1)')
check(W.panels.hub["children"][1]["children"][3]["text"] == "Driver assistant for openOMSI", "language switches to English")

run('W.emit("stop")')
print("toasts:", list(W.toasts.values()))
warn = [x for x in W.log.values() if x.startswith("WARN")]
check(not warn, "no warnings in the log")
print("RESULT:", "PASS" if ok else "FAIL")
sys.exit(0 if ok else 1)
