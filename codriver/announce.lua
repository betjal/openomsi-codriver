-- announce.lua: stop announcements for every map, stop and bus.
--
-- After the bus leaves a stop: chime, then "Next stop: <name>." At the last stop of the trip
-- also "Final stop". At the start of a trip optionally "Line 5 to Hauptbahnhof".
-- The whole trip's names are made ready in the background when the trip starts, so the
-- announcement plays on time.

local i18n = require("i18n")
local tts = require("tts")

local M = {}
local cfg = {}
local pending_timer = nil
local announced_for = nil   -- next stop number already announced
local sounds = {}

-- Replacements so the speech engine reads abbreviations as words. Per language,
-- whole words only. More in data/aussprache.txt ("Hbf = Hauptbahnhof", one per line).
local DEFAULT_SUBS = {
  de = { { "Hbf", "Hauptbahnhof" }, { "Bhf", "Bahnhof" }, { "Bf", "Bahnhof" }, { "Str", "Straße" },
         { "str", "straße" }, { "Pl", "Platz" }, { "U", "U-Bahn" }, { "S", "S-Bahn" },
         { "ZOB", "Zentraler Omnibusbahnhof" } },
  en = { { "St", "Street" }, { "Rd", "Road" }, { "Stn", "Station" }, { "Sq", "Square" }, { "Ave", "Avenue" } },
  fr = { { "Gare", "Gare" } },
  pl = { { "ul", "ulica" }, { "pl", "plac" }, { "al", "aleja" } },
}

local user_subs = nil

local function load_user_subs()
  user_subs = {}
  local text = omsi.files.read("aussprache.txt")
  if not text then
    omsi.files.write("aussprache.txt",
      "# Aussprache: links wie es auf dem Fahrplan steht, rechts wie es gesprochen wird.\n" ..
      "# Ganze Wörter, eine Zeile je Ersatz. Beispiel:\n" ..
      "# Hbf = Hauptbahnhof\n" ..
      "# Spandau, Rathaus = Rathaus Spandau\n")
    return
  end
  for line in text:gmatch("[^\r\n]+") do
    if not line:match("^%s*#") then
      local a, b = line:match("^%s*(.-)%s*=%s*(.-)%s*$")
      if a and a ~= "" then user_subs[#user_subs + 1] = { a, b } end
    end
  end
end

local function escape(p)
  return (p:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
end

-- A stop name as it should be spoken.
function M.spoken_name(name)
  if not name then return "" end
  local s = name
  -- whole name replacements of the player first
  for _, r in ipairs(user_subs or {}) do
    if s == r[1] then return r[2] end
  end
  -- leave out platform and technical tails: "Markt [2]", "Markt (Steig B)", "Markt/Bstg 3"
  s = s:gsub("%s*%b[]", ""):gsub("%s*%(%s*[Ss]teig.-%)", ""):gsub("%s*/%s*[Bb]?[Ss]tg%.?%s*%w+$", "")
  s = s:gsub("_", " ")
  local subs = {}
  for _, r in ipairs(user_subs or {}) do subs[#subs + 1] = r end
  for _, r in ipairs(DEFAULT_SUBS[i18n.lang] or {}) do subs[#subs + 1] = r end
  for _, r in ipairs(subs) do
    local from = escape(r[1])
    -- "Hbf" or "Hbf." as a word, also "Bahnhofstr." at the end of a word for "str"
    s = s:gsub("%f[%w]" .. from .. "%.?%f[%W]", r[2])
    if r[1] == "str" then s = s:gsub("(%a)str%.", "%1straße") end
  end
  s = s:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
  return s
end

local function bus_key()
  return omsi.bus and omsi.bus.file and omsi.bus.file() or omsi.vehicle() or "?"
end

function M.bus_disabled()
  local off = omsi.storage.get("announce_off_buses") or {}
  return off[bus_key()] == true
end

function M.set_bus_disabled(on)
  local off = omsi.storage.get("announce_off_buses") or {}
  off[bus_key()] = on or nil
  omsi.storage.set("announce_off_buses", off)
end

local function culture()
  return i18n.culture[i18n.lang] or "de-DE"
end

local function play(file)
  local id = omsi.audio.play(file, { on_bus = true, volume = (cfg.volume or 80) / 100, range = 8 })
  if id then sounds[#sounds + 1] = id end
  return id
end

-- Plays the chime (if on) and then the text. `own` is the stop name for own recordings.
-- Waits up to 6 s for a text still being made.
function M.speak(text, own)
  if not cfg.on then return end
  local lang = i18n.lang
  local function voice(tries)
    local f = tts.ready(text, lang, own)
    if f then
      play(f)
    elseif tries > 0 and (tts.backend and not tts.failed[tts.cache_file(text, lang)]) then
      omsi.after(0.5, function() voice(tries - 1) end)
    end
  end
  tts.prepare(text, lang, culture(), own)
  if cfg.gong then
    play("sounds/gong.wav")
    omsi.after(1.7, function() voice(12) end)
  else
    voice(12)
  end
end

-- The texts of every stop of the trip, made ready in the background.
local function prepare_trip()
  if not omsi.duty.active() then return end
  local stops = omsi.duty.stops()
  local n = #stops
  for i, st in ipairs(stops) do
    if st.stops ~= false and not st.closed and i > 1 then
      local name = M.spoken_name(st.name)
      local text = (i == n) and i18n.say("final", name) or i18n.say("next", name)
      tts.prepare(text, i18n.lang, culture(), st.name)
      if cfg.arrive then tts.prepare(i18n.say("arrive", name), i18n.lang, culture()) end
    end
  end
  if cfg.line then
    local d = omsi.duty.get()
    if d and d.terminus then
      tts.prepare(i18n.say("line", d.line or "", M.spoken_name(d.terminus)), i18n.lang, culture())
    end
  end
end

local function is_last(number)
  local stops = omsi.duty.stops()
  -- the last stop the bus calls at
  for i = #stops, 1, -1 do
    if stops[i].stops ~= false and not stops[i].closed then return number == stops[i].number end
  end
  return false
end

local function announce_next()
  pending_timer = nil
  if not cfg.on or M.bus_disabled() then return end
  local d = omsi.duty.get()
  if not d or not d.next_stop or d.trip_done then return end
  local st = d.next_stop
  if announced_for == st.number then return end
  announced_for = st.number
  local name = M.spoken_name(st.name)
  local text = is_last(st.number) and i18n.say("final", name) or i18n.say("next", name)
  M.speak(text, st.name)
end

function M.configure(c)
  cfg = c
  tts.configure({ voice = c.voice, rate = c.rate })
end

function M.test()
  local was = cfg.on
  cfg.on = true
  M.speak(i18n.say("test"))
  cfg.on = was
end

function M.start()
  load_user_subs()
  tts.detect()

  omsi.on("trip_start", function(trip, name, terminus)
    announced_for = nil
    prepare_trip()
    if cfg.on and cfg.line and not M.bus_disabled() then
      local d = omsi.duty.get()
      if d and d.terminus then
        omsi.after(2, function()
          M.speak(i18n.say("line", d.line or "", M.spoken_name(d.terminus)))
        end)
      end
    end
  end)

  omsi.on("duty_start", function()
    announced_for = nil
    omsi.after(1, prepare_trip)
  end)

  -- leaving a stop: the next one is announced a little later
  omsi.on("stop_depart", function()
    if pending_timer then omsi.cancel(pending_timer) end
    pending_timer = omsi.after(math.max(0.5, cfg.delay or 3), announce_next)
  end)

  -- a stop skipped, or the duty moved on without a departure (teleport, start of a trip)
  omsi.on("next_stop", function(new, old)
    if not pending_timer and old ~= nil and not omsi.duty.at_stop() then
      pending_timer = omsi.after(math.max(0.5, cfg.delay or 3), announce_next)
    end
  end)

  omsi.on("stop_arrive", function(name)
    if cfg.on and cfg.arrive and not M.bus_disabled() then
      M.speak(i18n.say("arrive", M.spoken_name(name)), nil)
    end
  end)

  omsi.on("vehicle", function()
    announced_for = nil
  end)

  -- every few minutes: names that had no sound go to missing_stops.txt
  omsi.every(120, function()
    if tts.write_missing() then omsi.log(i18n.t("tts_missing")) end
  end)
  omsi.on("stop", function()
    tts.write_missing()
    omsi.audio.stop_all()
  end)

  if omsi.duty.active() then prepare_trip() end
end

function M.status()
  if tts.backend then return i18n.t("tts_ready", tts.backend) end
  return i18n.t("tts_ready", i18n.t("tts_none"))
end

return M
