-- devtools.lua: every variable of the bus, searchable, settable, and a watch list on screen.

local i18n = require("i18n")

local M = {}
local filter = ""
local kind = 1          -- 1 numbers, 2 strings, 3 system
local page = 1
local PER_PAGE = 18
local watch = {}        -- names
local SYS = { "Timegap", "GetTime", "Time", "Day", "Month", "Year", "DayOfYear", "PrecipType", "PrecipRate",
              "Weather_Temperature", "Weather_AbsHum", "SunAlt", "AutoClutch", "wearlifespan", "Pause" }

local function fmt(v)
  if v == nil then return "-" end
  if type(v) == "number" then
    if v == math.floor(v) and math.abs(v) < 1e9 then return string.format("%d", v) end
    return string.format("%.4g", v)
  end
  return tostring(v)
end

local function names()
  local list
  if kind == 3 then list = SYS
  elseif kind == 2 then list = omsi.vars("str") or {}
  else list = omsi.vars() or {} end
  if filter == "" then return list end
  local out, f = {}, filter:lower()
  for _, n in ipairs(list) do
    if n:lower():find(f, 1, true) then out[#out + 1] = n end
  end
  return out
end

local function value(n)
  if kind == 3 then return omsi.sys(n) end
  if kind == 2 then return omsi.str(n) end
  return omsi.var(n)
end

-- the table's rows and the page line, also for ui.update while the player types
function M.rows()
  local t = i18n.t
  local list = names()
  local pages = math.max(1, math.ceil(#list / PER_PAGE))
  if page > pages then page = pages end
  local rows = {}
  for i = (page - 1) * PER_PAGE + 1, math.min(#list, page * PER_PAGE) do
    local n = list[i]
    local v = value(n)
    local s = fmt(v)
    if #s > 40 then s = s:sub(1, 40) .. "…" end
    rows[#rows + 1] = { n, s }
  end
  if not omsi.has_vehicle() and kind ~= 3 then rows = { { t("no_bus"), "" } } end
  return rows, t("dev_count", #list, page, pages)
end

function M.panel()
  local t = i18n.t
  local rows, count = M.rows()
  return { anchor = "right", x = 16, width = 440, draggable = true, accent = "#B388FF", children = {
    { type = "row", children = {
      { type = "icon", name = "code", color = "#B388FF" },
      { type = "text", text = t("dev_title"), size = 16, weight = "bold", grow = true },
      { type = "button", id = "close", icon = "close" },
    } },
    { type = "tabs", id = "kind", tabs = t("dev_kind"), selected = kind },
    { type = "input", id = "filter", text = filter, placeholder = t("dev_filter"), max = 60 },
    { type = "table", id = "list", columns = { "Name", "" }, rows = rows, widths = { 0.62, 0.38 }, aligns = { "left", "right" }, size = 12 },
    { type = "row", children = {
      { type = "button", id = "prev", icon = "chevron_left", text = t("dev_prev") },
      { type = "text", id = "count", text = count, align = "center", grow = true, size = 12 },
      { type = "button", id = "next", icon = "chevron_right", text = t("dev_next") },
    } },
    { type = "input", id = "set", placeholder = t("dev_set"), max = 120 },
    { type = "input", id = "watch", placeholder = t("dev_watch"), max = 80 },
  } }
end

function M.watch_panel()
  if #watch == 0 then return nil end
  local rows = {}
  for _, n in ipairs(watch) do
    local v = omsi.var(n)
    if v == nil then v = omsi.str(n) end
    if v == nil then v = omsi.sys(n) end
    rows[#rows + 1] = { n, fmt(v) }
  end
  return { anchor = "top_right", x = 16, y = 120, width = 300, draggable = true, background = "#14161AB0",
    children = {
      { type = "row", children = {
        { type = "text", text = i18n.t("dev_watch_title"), weight = "bold", size = 12, grow = true },
        { type = "button", id = "clear", icon = "close" },
      } },
      { type = "table", columns = { "", "" }, rows = rows, widths = { 0.6, 0.4 }, aligns = { "left", "right" }, size = 12 },
    } }
end

-- returns true when the panel should be drawn again
function M.change(element, v)
  if element == "kind" then kind = v; page = 1; return true end
  if element == "filter" then filter = v or ""; page = 1; return true end
  return false
end

function M.click(element)
  local t = i18n.t
  if element == "prev" then page = math.max(1, page - 1); return true end
  if element == "next" then page = page + 1; return true end
  if element == "set" then
    local text = omsi.ui.value and omsi.ui.value("dev", "set") or nil
    return M.set_line(text)
  end
  if element == "watch" then
    local text = omsi.ui.value and omsi.ui.value("dev", "watch") or nil
    if text and text:match("%S") then
      for n in text:gmatch("[^,;%s]+") do
        local known = false
        for _, w in ipairs(watch) do if w == n then known = true end end
        if not known and #watch < 12 then watch[#watch + 1] = n end
      end
      omsi.storage.set("watch", watch)
    end
    return true
  end
  return false
end

function M.set_line(text)
  local t = i18n.t
  if not text then return false end
  local n, v = text:match("^%s*([%w_%.]+)%s*=%s*(.-)%s*$")
  if not n then return false end
  local ok
  local num = tonumber(v)
  if num and omsi.var(n) ~= nil then
    ok = pcall(omsi.set_var, n, num)
  else
    ok = pcall(omsi.set_str, n, (v:gsub('^"(.*)"$', "%1")))
  end
  if ok then omsi.ui.toast(t("dev_set_ok", n, v), { icon = "edit", seconds = 3 })
  else omsi.ui.toast(t("dev_set_fail", n), { icon = "warning", seconds = 4 }) end
  return true
end

function M.clear_watch()
  watch = {}
  omsi.storage.set("watch", watch)
end

function M.start()
  watch = omsi.storage.get("watch") or {}
end

return M
