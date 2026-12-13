-- pax.lua: passengers at the stops as a percentage of the map's own amount, by time of day.
--
-- openOMSI's people setting is relative to the map: 1 = the amount the map's files give for
-- that hour (global.cfg's [trafficdensity_passenger] curve and the stops' own numbers), 0 to 3.
-- So 100 % here is exactly what OMSI's files would give, 50 % half, 200 % twice as many.
-- A schedule per kind of day: "from 06:30 120 %", "from 09:00 80 %", ... The values between
-- two entries blend (or stay until the next entry, "in steps"). Edited in the game.

local i18n = require("i18n")
local planner = require("planner")

local M = {}
local cfg = {}
local sched                 -- { weekday = { {m = minutes, p = percent}, ... }, saturday, sunday, steps = bool }
local edit_kind = "weekday"
local set_value = nil       -- what we set last
local restore = nil         -- the player's own value
local KINDS = { "weekday", "saturday", "sunday" }
local MAX_ROWS = 16

local DEFAULT = {
  weekday = { { 0, 10 }, { 300, 40 }, { 390, 110 }, { 450, 150 }, { 540, 80 }, { 720, 100 }, { 900, 120 },
              { 1020, 140 }, { 1140, 70 }, { 1260, 40 }, { 1380, 15 } },
  saturday = { { 0, 20 }, { 360, 20 }, { 540, 70 }, { 660, 110 }, { 900, 100 }, { 1080, 70 }, { 1260, 35 } },
  sunday = { { 0, 20 }, { 480, 15 }, { 600, 50 }, { 720, 75 }, { 960, 70 }, { 1140, 45 }, { 1320, 20 } },
}

local function default_schedule()
  local s = { steps = false }
  for k, list in pairs(DEFAULT) do
    s[k] = {}
    for _, e in ipairs(list) do s[k][#s[k] + 1] = { m = e[1], p = e[2] } end
  end
  return s
end

local function sort(list)
  table.sort(list, function(a, b) return a.m < b.m end)
end

local function save()
  omsi.storage.set("pax_schedule", sched)
end

local function load()
  local s = omsi.storage.get("pax_schedule")
  if type(s) ~= "table" or type(s.weekday) ~= "table" then s = default_schedule() end
  for _, k in ipairs(KINDS) do
    s[k] = s[k] or {}
    if #s[k] == 0 then s[k][1] = { m = 0, p = 100 } end
    sort(s[k])
  end
  sched = s
end

local function hhmm(m)
  return string.format("%02d:%02d", (m // 60) % 24, m % 60)
end

local function parse_time(text)
  local h, mi = (text or ""):match("^%s*(%d%d?)[:%.]?(%d%d)%s*$")
  if not h then h = (text or ""):match("^%s*(%d%d?)%s*$"); mi = "0" end
  h, mi = tonumber(h), tonumber(mi)
  if not h or h > 23 or mi > 59 then return nil end
  return h * 60 + mi
end

-- percent at `minutes` after midnight for a list (wraps round midnight)
function M.percent_at(list, minutes, steps)
  local n = #list
  if n == 1 then return list[1].p end
  local prev, nxt = list[n], list[1]
  for i = 1, n do
    if list[i].m <= minutes then prev = list[i]; nxt = list[i % n + 1] end
  end
  if minutes < list[1].m then prev, nxt = list[n], list[1] end
  if steps then return prev.p end
  local span = (nxt.m - prev.m) % 1440
  if span == 0 then return prev.p end
  local into = (minutes - prev.m) % 1440
  return prev.p + (nxt.p - prev.p) * into / span
end

function M.now()
  local kind = planner.day_type(omsi.world.date())
  local minutes = ((omsi.world.time() or 43200) // 60) % 1440
  return M.percent_at(sched[kind], minutes, sched.steps), kind
end

local function can_change()
  local i = omsi.info()
  return i and not i.multiplayer
end

function M.tick()
  if not cfg.on or not can_change() then return end
  local current = omsi.people.density()
  if restore == nil then
    restore = omsi.storage.get("pax_restore") or current
    omsi.storage.set("pax_restore", restore)
  end
  local pct = M.now()
  local want = math.floor(math.max(0, math.min(300, pct)) + 0.5) / 100
  if not current or math.abs(current - want) >= 0.005 then
    if omsi.people.set_density(want) then set_value = want end
  end
end

function M.give_back()
  local r = omsi.storage.get("pax_restore") or restore
  if r and can_change() then omsi.people.set_density(r) end
  omsi.storage.set("pax_restore", nil)
  restore, set_value = nil, nil
end

function M.configure(c)
  local was = cfg.on
  cfg = c
  if sched and was and not c.on then M.give_back() end
  if sched and c.on and not was then M.tick() end
end

function M.start()
  load()
  omsi.on("minute", M.tick)
  omsi.on("day", M.tick)
  omsi.on("stop", function() save(); if cfg.on then M.give_back() end end)
  omsi.after(2, M.tick)
end

---------------------------------------------------------------------------------------------
-- editor

local function curve(kind)
  local v = {}
  for h = 0, 23 do v[#v + 1] = M.percent_at(sched[kind], h * 60, sched.steps) end
  return v
end

function M.panel()
  local t = i18n.t
  local dt = t("daytype")
  local list = sched[edit_kind]
  local pct, kind = M.now()
  local ch = {
    { type = "row", children = {
      { type = "icon", name = "groups", color = "#81C784" },
      { type = "text", text = t("pax_title"), size = 16, weight = "bold", grow = true },
      { type = "button", id = "close", icon = "close" },
    } },
    { type = "text", id = "now", size = 12, text = cfg.on and t("pax_now", omsi.clock and omsi.clock():sub(1, 5) or "", dt[kind], pct)
      or t("pax_off"), color = cfg.on and "#81C784" or "#B8B8B8" },
    { type = "tabs", id = "kind", tabs = { dt.weekday, dt.saturday, dt.sunday },
      selected = edit_kind == "weekday" and 1 or edit_kind == "saturday" and 2 or 3 },
    { type = "chart", id = "curve", values = curve(edit_kind), min = 0, max = 200, height = 56, style = "bars", fill = true },
    { type = "row", children = {
      { type = "text", text = t("pax_from"), size = 11, color = "#9A9A9A" },
      { type = "text", text = t("pax_percent"), size = 11, color = "#9A9A9A", grow = true, align = "center" },
    } },
  }
  for i, e in ipairs(list) do
    ch[#ch + 1] = { type = "row", children = {
      { type = "input", id = "t_" .. i, text = hhmm(e.m), max = 5 },
      { type = "slider", id = "p_" .. i, value = e.p, min = 0, max = 300, step = 5, grow = true },
      { type = "badge", id = "b_" .. i, text = string.format("%d %%", e.p) },
      { type = "button", id = "del_" .. i, icon = "delete", visible = #list > 1 },
    } }
  end
  ch[#ch + 1] = { type = "row", children = {
    { type = "button", id = "add", text = t("pax_add"), icon = "add", grow = true, visible = #list < MAX_ROWS },
    { type = "button", id = "copy", text = t("pax_copy"), icon = "content_copy", grow = true },
    { type = "button", id = "reset", text = t("pax_reset"), icon = "restart_alt", grow = true },
  } }
  ch[#ch + 1] = { type = "checkbox", id = "steps", text = t("pax_steps"), checked = sched.steps }
  ch[#ch + 1] = { type = "text", text = t("pax_hint"), size = 11, color = "#9A9A9A" }
  return { anchor = "right", x = 16, width = 440, draggable = true, accent = "#81C784", children = ch }
end

-- returns "redraw", "update" or nil
function M.change(element, value)
  local list = sched[edit_kind]
  if element == "kind" then edit_kind = KINDS[value] or "weekday"; return "redraw" end
  if element == "steps" then sched.steps = value; save(); M.tick(); return "update" end
  local i = element and tonumber(element:match("^p_(%d+)$"))
  if i and list[i] then
    list[i].p = math.floor(value + 0.5)
    save()
    omsi.ui.update("pax", "b_" .. i, { text = string.format("%d %%", list[i].p) })
    return "update"
  end
  i = element and tonumber(element:match("^t_(%d+)$"))
  if i and list[i] then
    local m = parse_time(value)
    if m then list[i].m = m; save() end
    return nil   -- sorted when Enter is pressed or the panel is drawn again
  end
  return nil
end

function M.click(element)
  local list = sched[edit_kind]
  local i = element and tonumber(element:match("^del_(%d+)$"))
  if i and #list > 1 then table.remove(list, i); save(); M.tick(); return "redraw" end
  if element and element:match("^t_%d+$") then sort(list); save(); M.tick(); return "redraw" end
  if element == "add" and #list < MAX_ROWS then
    -- halfway between the last entry and midnight, or an hour after it
    local last = list[#list]
    local m = math.min(1439, last.m + 60)
    for _, e in ipairs(list) do if e.m == m then m = math.max(0, m - 30) end end
    list[#list + 1] = { m = m, p = last.p }
    sort(list); save()
    return "redraw"
  end
  if element == "copy" then
    -- this day's schedule to the other kinds of day
    for _, k in ipairs(KINDS) do
      if k ~= edit_kind then
        sched[k] = {}
        for _, e in ipairs(list) do sched[k][#sched[k] + 1] = { m = e.m, p = e.p } end
      end
    end
    save(); M.tick()
    omsi.ui.toast(i18n.t("pax_copied"), { icon = "content_copy", seconds = 3 })
    return "redraw"
  end
  if element == "reset" then
    local d = default_schedule()
    sched[edit_kind] = d[edit_kind]
    save(); M.tick()
    return "redraw"
  end
  return nil
end

function M.refresh()
  local pct, kind = M.now()
  local dt = i18n.t("daytype")
  omsi.ui.update("pax", "now", { text = cfg.on and i18n.t("pax_now", omsi.clock():sub(1, 5), dt[kind], pct) or i18n.t("pax_off") })
  omsi.ui.update("pax", "curve", { values = curve(edit_kind) })
end

M._sched = function() return sched end
M._parse_time = parse_time

return M
