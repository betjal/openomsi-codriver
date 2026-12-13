-- planner.lua: AI traffic by weekday and time of day (passengers: pax.lua).
--
-- Once a game minute the planner works out a factor from profile.lua for the game's date and
-- clock and sets the traffic (as the game menu's slider) to base x factor. The game fills up or thins out on its own over the next seconds.
-- When the player moves the slider in the game menu, that becomes the new base.

local i18n = require("i18n")
local profile = require("profile")

local M = {}
local cfg = {}
local base_cars
local set_cars                    -- what the planner set last
local started = false
M.factor_traffic, M.daytype = 1, "weekday"

-- Easter Sunday (Gregorian), Meeus/Jones/Butcher
local function easter(y)
  local a = y % 19
  local b, c = y // 100, y % 100
  local d, e = b // 4, b % 4
  local f = (b + 8) // 25
  local g = (b - f + 1) // 3
  local h = (19 * a + b - d - g + 15) % 30
  local i, k = c // 4, c % 4
  local l = (32 + 2 * e + 2 * i - h - k) % 7
  local m = (a + 11 * h + 22 * l) // 451
  local month = (h + l - 7 * m + 114) // 31
  local day = ((h + l - 7 * m + 114) % 31) + 1
  return month, day
end

local function day_number(y, m, d)
  return os.time({ year = y, month = m, day = d, hour = 12 }) // 86400
end

-- Germany's nationwide public holidays
function M.is_holiday(y, m, d)
  local fixed = { ["1-1"] = true, ["5-1"] = true, ["10-3"] = true, ["12-25"] = true, ["12-26"] = true }
  if fixed[m .. "-" .. d] then return true end
  local em, ed = easter(y)
  local diff = day_number(y, m, d) - day_number(y, em, ed)
  return diff == -2 or diff == 1 or diff == 39 or diff == 50
end

function M.day_type(date)
  if not date then return "weekday" end
  if cfg.holidays and M.is_holiday(date.year, date.month, date.day) then return "sunday" end
  if date.weekday == 7 then return "sunday" end
  if date.weekday == 6 then return "saturday" end
  return "weekday"
end

local function blend(list, seconds)
  local h = (seconds / 3600) % 24
  local i = math.floor(h)
  local frac = h - i
  local a = list[i + 1] or 1
  local b = list[(i + 1) % 24 + 1] or a
  return a + (b - a) * frac
end

function M.factors()
  local date = omsi.world.date()
  local t = omsi.world.time() or 43200
  local kind = M.day_type(date)
  return blend(profile.traffic[kind], t), kind
end

local function can_change()
  local i = omsi.info()
  return i and not i.multiplayer
end

local function capture()
  local cars = omsi.traffic.density()
  base_cars = (cfg.base_cars and cfg.base_cars > 0) and cfg.base_cars or (cars or 100)
  -- keep the player's own values to give back at the end
  if omsi.storage.get("planner_restore") == nil then
    omsi.storage.set("planner_restore", { cars = cars })
  end
end

function M.tick()
  if not cfg.on or not can_change() then return end
  if not base_cars then capture() end
  local cars_now = omsi.traffic.density()
  local ft, kind = M.factors()
  -- the player moved a slider since: that is the new base at this factor
  if set_cars and cars_now and math.abs(cars_now - set_cars) > 1 and ft > 0.05 then
    base_cars = math.floor(cars_now / ft + 0.5)
  end
  M.factor_traffic, M.daytype = ft, kind
  local want_cars = math.max(0, math.min(500, math.floor(base_cars * ft + 0.5)))
  if not cars_now or math.abs(cars_now - want_cars) >= 1 then
    if omsi.traffic.set_density(want_cars) then set_cars = want_cars end
  else
    set_cars = cars_now
  end
end

function M.restore()
  local r = omsi.storage.get("planner_restore")
  if r and can_change() then
    if r.cars then omsi.traffic.set_density(r.cars) end
  end
  omsi.storage.set("planner_restore", nil)
  set_cars, base_cars = nil, nil
end

function M.configure(c)
  local was = cfg.on
  cfg = c
  if started and was and not c.on then M.restore() end
  if started and c.on and not was then M.tick() end
  base_cars = nil
end

function M.start()
  started = true
  omsi.on("minute", function() M.tick() end)
  omsi.on("day", function() M.tick() end)
  omsi.on("stop", function() if cfg.on then M.restore() end end)
  omsi.after(2, function() M.tick() end)
end

-- Panel content for the hub's planner page.
function M.panel_children()
  local ch = {}
  if not can_change() then
    ch[#ch + 1] = { type = "text", text = i18n.t("planner_off_mp"), size = 12 }
    return ch
  end
  local ft, kind = M.factors()
  local dt = i18n.t("daytype")
  ch[#ch + 1] = { type = "text", text = i18n.t("planner_now", dt[kind] or kind, ft * 100), weight = "medium" }
  ch[#ch + 1] = { type = "text", size = 12, text = i18n.t("planner_cars", omsi.traffic.density() or 0, base_cars or 0) }
  ch[#ch + 1] = { type = "chart", values = profile.traffic[kind], min = 0, max = 1.5, height = 56, style = "bars" }
  return ch
end

return M
