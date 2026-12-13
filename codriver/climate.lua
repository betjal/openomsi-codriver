-- climate.lua: engine and interior at a good temperature.
--
-- Every bus names its variables in its own scripts. The interior is Cabinair_Temp in every
-- bus (the game keeps it). For the engine the plugin looks for the usual names of
-- OMSI buses (coolant, engine or water temperature) and takes those the bus has.
-- More names: the setting "More variables", e.g. "oil_temp=90; ret_temp=60".

local i18n = require("i18n")

local M = {}
local cfg = {}
local found = nil            -- { {name, kind = "engine"|"cabin"|"extra", value} }
local timer = nil
local heat = nil             -- preheating: { from = {name = value}, elapsed, total, timer }

local ENGINE_PATTERNS = { "engine_temp", "eng_temp", "motor_temp", "motortemp", "enginetemp",
                          "coolant", "kuehlwasser", "kühlwasser", "water_temp", "watertemp",
                          "wassertemp", "kuehlmittel" }
local SKIP = { "weather", "cabinair", "soll", "target", "warn", "lamp", "light", "display", "anz", "max", "min" }

local function matches_any(s, list)
  for _, p in ipairs(list) do
    if s:find(p, 1, true) then return true end
  end
  return false
end

local function parse_extra(text)
  local list = {}
  for part in (text or ""):gmatch("[^;,\n]+") do
    local n, v = part:match("^%s*([%w_%.]+)%s*=%s*(-?[%d%.]+)%s*$")
    if n then list[#list + 1] = { name = n, value = tonumber(v) } end
  end
  return list
end

-- the bus's temperature variables
function M.scan()
  found = {}
  if not omsi.has_vehicle() then return found end
  local names = omsi.vars() or {}
  local have = {}
  for _, n in ipairs(names) do have[n] = true end
  if have["Cabinair_Temp"] or omsi.var("Cabinair_Temp") then
    found[#found + 1] = { name = "Cabinair_Temp", kind = "cabin" }
  end
  for _, n in ipairs(names) do
    local l = n:lower()
    if matches_any(l, ENGINE_PATTERNS) and not matches_any(l, SKIP) then
      found[#found + 1] = { name = n, kind = "engine" }
    end
  end
  for _, e in ipairs(parse_extra(cfg.extra)) do
    found[#found + 1] = { name = e.name, kind = "extra", value = e.value }
  end
  return found
end

local function target(e)
  if e.kind == "cabin" then return cfg.cabin or 21 end
  if e.kind == "engine" then return cfg.engine or 85 end
  return e.value
end

-- Sets every variable found. Returns the names set.
function M.apply(quiet)
  if not omsi.has_vehicle() then return {} end
  if not found then M.scan() end
  local done = {}
  for _, e in ipairs(found) do
    local v = target(e)
    if v and omsi.var(e.name) ~= nil then
      omsi.set_var(e.name, v)
      done[#done + 1] = e.name
    end
  end
  if not quiet then
    if #done > 0 then
      omsi.ui.toast(i18n.t("climate_done", table.concat(done, ", ")), { icon = "thermostat", seconds = 5 })
    else
      omsi.ui.toast(i18n.t("climate_none"), { icon = "warning", seconds = 6 })
    end
  end
  return done
end

-- Preheating like an auxiliary heater: from the temperatures now to the targets over
-- `minutes` of game time, then held for a minute so the bus's own scripts take over warm.
function M.preheat(minutes)
  if not omsi.has_vehicle() then return false end
  M.scan()
  if heat and heat.timer then omsi.cancel(heat.timer) end
  local from = {}
  for _, e in ipairs(found) do
    local v = omsi.var(e.name)
    if v ~= nil then from[e.name] = v end
  end
  if next(from) == nil then
    omsi.ui.toast(i18n.t("climate_none"), { icon = "warning", seconds = 6 })
    return false
  end
  heat = { from = from, elapsed = 0, total = math.max(0.1, minutes or 10) * 60 }
  heat.timer = omsi.every(1, function()
    if not omsi.has_vehicle() then omsi.cancel(heat.timer); heat = nil; return end
    heat.elapsed = heat.elapsed + 1
    local k = math.min(1, heat.elapsed / heat.total)
    for _, e in ipairs(found) do
      local a, b = heat.from[e.name], target(e)
      if a and b then omsi.set_var(e.name, a + (b - a) * k) end
    end
    if heat.elapsed >= heat.total + 60 then
      omsi.cancel(heat.timer)
      heat = nil
      omsi.ui.toast(i18n.t("preheat_done"), { icon = "local_fire_department", seconds = 5 })
    end
  end)
  omsi.ui.toast(i18n.t("preheat_start", math.floor(heat.total / 60 + 0.5)), { icon = "local_fire_department", seconds = 5 })
  return true
end

function M.preheating()
  if not heat then return nil end
  return math.min(1, heat.elapsed / heat.total), math.max(0, heat.total - heat.elapsed)
end

function M.stop_preheat()
  if heat and heat.timer then omsi.cancel(heat.timer) end
  heat = nil
end

local function arm()
  if timer then omsi.cancel(timer); timer = nil end
  if not cfg.on then return end
  if cfg.mode == 2 then
    -- hold: the bus's scripts cool or heat a little each frame, so set it again often
    timer = omsi.every(1, function() M.apply(true) end)
  end
end

function M.configure(c)
  cfg = c
  found = nil
  arm()
end

function M.start()
  omsi.on("vehicle", function(name)
    found = nil
    M.stop_preheat()
    if name and cfg.on then
      -- the bus's scripts run their init first
      omsi.after(3, function()
        M.scan()
        if cfg.mode == 3 then M.preheat(cfg.preheat_min) else M.apply(cfg.mode == 2) end
      end)
    end
  end)
  arm()
end

function M.list()
  if not found then M.scan() end
  return found
end

return M
