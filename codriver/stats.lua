-- stats.lua: driver statistics per map and date, kept in data/stats.json.
--
-- Counts: kilometres, driving time, trips, stops served (doors opened) and not served
-- (passed or skipped), departures early / on time / late, passengers boarded, tickets and
-- turnover, crashes, the average driving rating of finished trips.

local i18n = require("i18n")

local M = {}
local cfg = { early = 60, late = 180 }
local db = { version = 1, days = {} }
local dirty = false
local at_stop = nil          -- { number, opened }
local tab = 1
local FILE = "stats.json"

local FIELDS = { "km", "seconds", "trips", "stops", "unserved", "early", "ontime", "late",
                 "pax", "tickets", "money", "crashes", "rating_sum", "rating_n" }

local function today()
  return os.date("%Y-%m-%d")
end

local function map_name()
  return omsi.info_value("map") or "?"
end

local function new_rec()
  local r = {}
  for _, f in ipairs(FIELDS) do r[f] = 0 end
  return r
end

local function rec()
  local d = today()
  local m = map_name()
  db.days[d] = db.days[d] or {}
  db.days[d][m] = db.days[d][m] or new_rec()
  dirty = true
  return db.days[d][m]
end

local function add(field, n)
  local r = rec()
  r[field] = (r[field] or 0) + (n or 1)
end

local function load()
  local text = omsi.files.read(FILE)
  if text then
    local ok, t = pcall(omsi.json.decode, text)
    if ok and type(t) == "table" and type(t.days) == "table" then db = t end
  end
end

function M.save()
  if not dirty then return end
  omsi.files.write(FILE, omsi.json.encode(db))
  dirty = false
end

local function sum(into, r)
  for _, f in ipairs(FIELDS) do into[f] = (into[f] or 0) + (r[f] or 0) end
  return into
end

-- totals: by map, by day, overall
local function totals()
  local by_map, by_day, all = {}, {}, new_rec()
  for d, maps in pairs(db.days) do
    by_day[d] = new_rec()
    for m, r in pairs(maps) do
      by_map[m] = sum(by_map[m] or new_rec(), r)
      sum(by_day[d], r)
      sum(all, r)
    end
  end
  return by_map, by_day, all
end

local function money(v)
  return omsi.fmt and omsi.fmt.money and omsi.fmt.money(v) or string.format("%.2f", v)
end

local function duration(s)
  return string.format("%d:%02d h", s // 3600, (s % 3600) // 60)
end

local function rows_of(r)
  local avg = r.rating_n > 0 and string.format("%.0f %%", r.rating_sum / r.rating_n) or "-"
  local t = i18n.t
  local served = r.stops + r.unserved
  local share = served > 0 and string.format("  (%.0f %%)", 100 * r.stops / served) or ""
  local deps = r.early + r.ontime + r.late
  local pct = function(n) return deps > 0 and string.format("%d  (%.0f %%)", n, 100 * n / deps) or tostring(n) end
  return {
    { t("k_km"), string.format("%.1f", r.km) },
    { t("k_time"), duration(math.floor(r.seconds)) },
    { t("k_trips"), tostring(r.trips) },
    { t("k_stops"), tostring(r.stops) .. share },
    { t("k_unserved"), tostring(r.unserved) },
    { t("k_early"), pct(r.early) },
    { t("k_ontime"), pct(r.ontime) },
    { t("k_late"), pct(r.late) },
    { t("k_pax"), tostring(r.pax) },
    { t("k_tickets"), tostring(r.tickets) },
    { t("k_money"), money(r.money) },
    { t("k_crashes"), tostring(r.crashes) },
    { t("k_rating"), avg },
  }
end

local function sorted_keys(t, desc)
  local k = {}
  for key in pairs(t) do k[#k + 1] = key end
  table.sort(k, function(a, b) if desc then return a > b end return a < b end)
  return k
end

function M.panel()
  local t = i18n.t
  local by_map, by_day, all = totals()
  local body
  if tab == 1 then
    local d = today()
    local r = new_rec()
    for _, mr in pairs(db.days[d] or {}) do sum(r, mr) end
    body = { type = "table", columns = { t("col_what"), t("col_value") }, rows = rows_of(r), widths = { 0.62, 0.38 }, aligns = { "left", "right" } }
  elseif tab == 2 then
    local rows = {}
    for _, m in ipairs(sorted_keys(by_map)) do
      local r = by_map[m]
      rows[#rows + 1] = { m, string.format("%.0f", r.km), tostring(r.stops), tostring(r.pax), money(r.money) }
      if #rows >= 40 then break end
    end
    body = { type = "table", columns = { t("col_map"), t("col_km"), t("col_stops"), t("col_pax"), t("col_money") },
             rows = rows, widths = { 0.36, 0.14, 0.14, 0.16, 0.2 }, aligns = { "left", "right", "right", "right", "right" } }
  elseif tab == 3 then
    local rows, kms = {}, {}
    for _, d in ipairs(sorted_keys(by_day, true)) do
      local r = by_day[d]
      rows[#rows + 1] = { d, string.format("%.0f", r.km), tostring(r.stops), tostring(r.pax), money(r.money) }
      if #rows >= 30 then break end
    end
    for i = #rows, 1, -1 do kms[#kms + 1] = tonumber(rows[i][2]) or 0 end
    body = { type = "box", color = "#4FC3F7", children = {
      { type = "chart", values = (#kms > 1) and kms or { 0, 0 }, height = 48, style = "bars" },
      { type = "table", columns = { t("col_date"), t("col_km"), t("col_stops"), t("col_pax"), t("col_money") },
        rows = rows, widths = { 0.3, 0.15, 0.15, 0.18, 0.22 }, aligns = { "left", "right", "right", "right", "right" } },
    } }
  else
    body = { type = "table", columns = { t("col_what"), t("col_value") }, rows = rows_of(all), widths = { 0.62, 0.38 }, aligns = { "left", "right" } }
  end
  return { anchor = "center", width = 520, draggable = true, accent = "#34B26E", children = {
    { type = "row", children = {
      { type = "icon", name = "query_stats", color = "#34B26E" },
      { type = "text", text = t("stats_title"), size = 16, weight = "bold", grow = true },
      { type = "button", id = "close", icon = "close" },
    } },
    { type = "tabs", id = "tab", tabs = { t("tab_today"), t("tab_maps"), t("tab_days"), t("tab_total") }, selected = tab },
    body,
    { type = "row", children = {
      { type = "button", id = "export", text = t("export"), icon = "download", grow = true },
      { type = "button", id = "reset", text = t("reset_day"), icon = "restart_alt", grow = true },
    } },
  } }
end

function M.set_tab(n) tab = n end

function M.export()
  local lines = { "date;map;km;driving_hours;trips;stops_served;stops_not_served;early;on_time;late;passengers;tickets;turnover;crashes;avg_rating" }
  for _, d in ipairs(sorted_keys(db.days)) do
    for _, m in ipairs(sorted_keys(db.days[d])) do
      local r = db.days[d][m]
      local function dec(v, n) return (string.format("%." .. n .. "f", v):gsub("%.", ",")) end
      local avg = r.rating_n > 0 and dec(r.rating_sum / r.rating_n, 1) or ""
      local cells = { d, (m:gsub(";", ",")), dec(r.km, 2), dec(r.seconds / 3600, 2), r.trips, r.stops, r.unserved,
                      r.early, r.ontime, r.late, r.pax, r.tickets, dec(r.money, 2), r.crashes, avg }
      for i, c in ipairs(cells) do cells[i] = tostring(c) end
      lines[#lines + 1] = table.concat(cells, ";")
    end
  end
  local name = "statistik_" .. os.date("%Y-%m-%d") .. ".csv"
  omsi.files.write(name, "\239\187\191" .. table.concat(lines, "\r\n") .. "\r\n")
  return omsi.files.dir() .. "/" .. name
end

function M.reset_today()
  db.days[today()] = nil
  dirty = true
  M.save()
end

function M.configure(c)
  cfg = c
end

local function enabled()
  return cfg.on
end

function M.start()
  load()

  omsi.on("frame", function(dt)
    if not enabled() or not omsi.has_vehicle() then return end
    local v = omsi.speed() or 0
    if v ~= 0 then
      add("km", math.abs(v) * dt / 3600)
      add("seconds", dt)
    elseif omsi.duty.active() then
      add("seconds", dt)
    end
  end)

  omsi.on("stop_arrive", function(name, id, number)
    if not enabled() then return end
    at_stop = { number = number, opened = omsi.bus.doors_open and omsi.bus.doors_open() or false }
  end)

  omsi.on("doors", function(open)
    if open and at_stop then at_stop.opened = true end
  end)

  omsi.on("stop_depart", function(name, id, number, delay)
    if not enabled() then at_stop = nil; return end
    -- no arrival seen (the trip began at this stop, or a teleport): nothing to judge
    if not at_stop then return end
    if at_stop.opened then
      add("stops")
      delay = delay or 0
      if delay < -(cfg.early or 60) then add("early")
      elseif delay > (cfg.late or 180) then add("late")
      else add("ontime") end
    else
      add("unserved")
    end
    at_stop = nil
  end)

  omsi.on("stops_skipped", function(count)
    if enabled() then add("unserved", count or 1) end
  end)

  omsi.on("trip_done", function(trip, how, driving)
    if not enabled() then return end
    if how == "arrived" then add("trips") end
    if driving then add("rating_sum", driving); add("rating_n") end
  end)

  omsi.on("passenger_board", function(count)
    if enabled() then add("pax", count or 1) end
  end)

  omsi.on("ticket_sold", function(name, price)
    if not enabled() then return end
    add("tickets")
    add("money", price or 0)
  end)

  omsi.on("crash", function()
    if enabled() then add("crashes") end
  end)

  omsi.every(60, M.save)
  omsi.on("stop", M.save)
end

-- for tests
M._db = function() return db end

return M
