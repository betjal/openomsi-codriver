--@full_access
-- CoDriver - driver assistant for openOMSI (unofficial)
-- https://github.com/betjal/openomsi_codriver - MIT licence
--
-- Stop announcements by speech synthesis for every map and bus, an AI planner for traffic and
-- passengers by weekday and hour, driver statistics per map and date, temperature control and
-- developer tools for the bus's variables. Panels can be dragged anywhere.
--
-- Full access (the line above) is asked for only for the speech engine of the system
-- (Windows SAPI, macOS say, Linux espeak-ng) and to read the bus's files for the list of
-- liveries. Deny it and everything else works; announcements then play only your own
-- recordings in data/stops/, and a livery is chosen by typing its name.
--
-- Keys (change them here):
local VERSION = "0.1.0"
local KEY_HUB = "Ctrl+Shift+KeyA"
local KEY_STATS = "Ctrl+Shift+KeyS"
local KEY_DEV = "Ctrl+Shift+KeyD"
local KEY_LIVERY = "Ctrl+Shift+KeyL"
local KEY_PAX = "Ctrl+Shift+KeyP"

local i18n = require("i18n")
local announce = require("announce")
local planner = require("planner")
local stats = require("stats")
local climate = require("climate")
local devtools = require("devtools")
local livery = require("livery")
local pax = require("pax")

local ui = omsi.ui
local S = {}               -- the settings' values
local open = { hub = false, stats = false, dev = false, livery = false, pax = false }

---------------------------------------------------------------------------------------------
-- language

local function default_language()
  local ok, g = pcall(omsi.game.settings)
  local l = ok and g and tostring(g.ui_language or g.language or ""):lower() or ""
  if l:find("^de") or l:find("^ger") then return "Deutsch" end
  if l:find("^fr") then return "Français" end
  if l:find("^pl") then return "Polski" end
  if l == "" then return "Deutsch" end
  return "English"
end

local lang_name = omsi.storage.get("language") or default_language()
i18n.set(i18n.code_of_name(lang_name))
local t = i18n.t

---------------------------------------------------------------------------------------------
-- settings

local function declare()
  return omsi.plugin.settings({
    { key = "language", type = "choice", label = t("s_language"), choices = i18n.names, default = lang_name },
    { key = "ann_on", type = "bool", label = t("s_ann_on"), default = true },
    { key = "ann_volume", type = "number", label = t("s_ann_volume"), default = 80, min = 0, max = 100, step = 5 },
    { key = "ann_gong", type = "bool", label = t("s_ann_gong"), default = true },
    { key = "ann_line", type = "bool", label = t("s_ann_line"), default = false },
    { key = "ann_arrive", type = "bool", label = t("s_ann_arrive"), default = false },
    { key = "ann_delay", type = "number", label = t("s_ann_delay"), default = 3, min = 0, max = 30, step = 1 },
    { key = "ann_voice", type = "text", label = t("s_ann_voice"), default = "" },
    { key = "ann_rate", type = "number", label = t("s_ann_rate"), default = 0, min = -5, max = 5, step = 1 },
    { key = "planner_on", type = "bool", label = t("s_planner_on"), default = false },
    { key = "planner_cars", type = "number", label = t("s_planner_cars"), default = 0, min = 0, max = 500, step = 5 },
    { key = "planner_holidays", type = "bool", label = t("s_planner_holidays"), default = true },
    { key = "pax_on", type = "bool", label = t("s_pax_on"), default = false },
    { key = "stats_on", type = "bool", label = t("s_stats_on"), default = true },
    { key = "stats_early", type = "number", label = t("s_stats_early"), default = 60, min = 0, max = 600, step = 10 },
    { key = "stats_late", type = "number", label = t("s_stats_late"), default = 180, min = 0, max = 900, step = 10 },
    { key = "climate_on", type = "bool", label = t("s_climate_on"), default = false },
    { key = "climate_mode", type = "choice", label = t("s_climate_mode"), choices = t("s_climate_modes"), default = t("s_climate_modes")[1] },
    { key = "climate_engine", type = "number", label = t("s_climate_engine"), default = 85, min = 40, max = 100, step = 1 },
    { key = "climate_cabin", type = "number", label = t("s_climate_cabin"), default = 21, min = 10, max = 30, step = 0.5 },
    { key = "climate_extra", type = "text", label = t("s_climate_extra"), default = "" },
    { key = "preheat_min", type = "number", label = t("s_preheat_min"), default = 10, min = 1, max = 60, step = 1 },
    { key = "livery_roots", type = "text", label = t("s_livery_roots"), default = "" },
    { key = "dev_on", type = "bool", label = t("s_dev_on"), default = true },
  }, "CoDriver")
end

local function apply()
  announce.configure({
    on = S.ann_on, volume = S.ann_volume, gong = S.ann_gong, line = S.ann_line, arrive = S.ann_arrive,
    delay = S.ann_delay, voice = S.ann_voice or "", rate = S.ann_rate or 0,
  })
  planner.configure({ on = S.planner_on, base_cars = S.planner_cars, holidays = S.planner_holidays })
  pax.configure({ on = S.pax_on })
  livery.configure({ roots = S.livery_roots })
  stats.configure({ on = S.stats_on, early = S.stats_early, late = S.stats_late })
  local modes = t("s_climate_modes")
  local mode = 1
  for i, m in ipairs(modes) do if S.climate_mode == m then mode = i end end
  climate.configure({
    on = S.climate_on, mode = mode, preheat_min = S.preheat_min,
    engine = S.climate_engine, cabin = S.climate_cabin, extra = S.climate_extra,
  })
end

S = declare()
apply()

---------------------------------------------------------------------------------------------
-- panels

local function focus_if_needed()
  local any = open.hub or open.stats or open.dev or open.livery or open.pax
  ui.focus(any)
end

local function hub_panel()
  local has_bus = omsi.has_vehicle()
  local ch = {
    { type = "row", children = {
      { type = "icon", name = "support_agent", color = "#F47F30" },
      { type = "text", text = t("title"), size = 18, weight = "bold" },
      { type = "text", text = t("hub_sub"), size = 12, color = "#B8B8B8", grow = true, wrap = false },
      { type = "button", id = "close", icon = "close" },
    } },
    { type = "divider" },
    { type = "checkbox", id = "ann_on", text = t("mod_announce"), checked = S.ann_on },
    { type = "text", text = announce.status(), size = 11, color = "#B8B8B8" },
    { type = "row", visible = has_bus, children = {
      { type = "checkbox", id = "bus_off", text = t("bus_off"), checked = has_bus and announce.bus_disabled() or false, grow = true },
      { type = "button", id = "test", text = t("test_announce"), icon = "campaign" },
    } },
    { type = "checkbox", id = "planner_on", text = t("mod_planner"), checked = S.planner_on },
  }
  if S.planner_on then
    ch[#ch + 1] = { type = "box", color = "#4FC3F7", children = planner.panel_children() }
  end
  ch[#ch + 1] = { type = "checkbox", id = "pax_on", text = t("mod_pax"), checked = S.pax_on }
  ch[#ch + 1] = { type = "checkbox", id = "stats_on", text = t("mod_stats"), checked = S.stats_on }
  ch[#ch + 1] = { type = "checkbox", id = "climate_on", text = t("mod_climate"), checked = S.climate_on }
  local heat, left = climate.preheating()
  ch[#ch + 1] = { type = "row", visible = has_bus, children = {
    { type = "button", id = "temper", text = t("temper_now"), icon = "thermostat", grow = true },
    { type = "button", id = "preheat", text = t("preheat"), icon = "local_fire_department", grow = true },
  } }
  if heat then
    ch[#ch + 1] = { type = "text", size = 11, text = t("preheat_left", left // 60, left % 60) }
    ch[#ch + 1] = { type = "bar", value = heat, color = "#FF7043" }
  end
  ch[#ch + 1] = { type = "checkbox", id = "dev_on", text = t("mod_dev"), checked = S.dev_on }
  ch[#ch + 1] = { type = "divider" }
  ch[#ch + 1] = { type = "row", children = {
    { type = "button", id = "open_stats", text = t("open_stats"), icon = "query_stats", grow = true },
    { type = "button", id = "open_dev", text = t("open_dev"), icon = "code", grow = true, visible = S.dev_on },
    { type = "button", id = "open_settings", text = t("open_settings"), icon = "settings", grow = true },
  } }
  ch[#ch + 1] = { type = "row", children = {
    { type = "button", id = "open_livery", text = t("open_livery"), icon = "format_paint", grow = true },
    { type = "button", id = "open_pax", text = t("open_pax"), icon = "groups", grow = true },
  } }
  ch[#ch + 1] = { type = "text", text = t("hint_keys"), size = 11, color = "#9A9A9A" }
  ch[#ch + 1] = { type = "text", text = t("hint_keys2"), size = 11, color = "#9A9A9A" }
  return { anchor = "left", x = 16, width = 460, draggable = true, accent = "#F47F30", children = ch }
end

local function draw()
  if open.hub then ui.set("hub", hub_panel()) else ui.remove("hub") end
  if open.stats then ui.set("stats", stats.panel()) else ui.remove("stats") end
  if open.dev and S.dev_on then ui.set("dev", devtools.panel()) else ui.remove("dev") end
  if open.livery then ui.set("livery", livery.panel()) else ui.remove("livery") end
  if open.pax then ui.set("pax", pax.panel()) else ui.remove("pax") end
  local w = S.dev_on and devtools.watch_panel()
  if w then ui.set("watch", w) else ui.remove("watch") end
end

local function show(which, on)
  if on == nil then on = not open[which] end
  open[which] = on
  draw()
  focus_if_needed()
end

-- refresh what is open, twice a second; the variable list only in place while typing
omsi.every(0.5, function()
  if open.hub then ui.set("hub", hub_panel()) end
  if open.dev and S.dev_on then
    local rows, count = devtools.rows()
    ui.update("dev", "list", { rows = rows })
    ui.update("dev", "count", { text = count })
  end
  if open.pax then pax.refresh() end
  local w = S.dev_on and devtools.watch_panel()
  if w then ui.set("watch", w) else ui.remove("watch") end
end)
omsi.every(5, function()
  if open.stats then ui.set("stats", stats.panel()) end
end)

---------------------------------------------------------------------------------------------
-- clicks and changes

local function set(key, value)
  omsi.plugin.set_setting(key, value)
  S[key] = value
  apply()
end

omsi.on("ui_click", function(panel, element)
  if element == "close" then
    if open[panel] ~= nil then show(panel, false) end
    return
  end
  if panel == "hub" then
    if element == "test" then announce.test()
    elseif element == "temper" then climate.scan(); climate.apply(false)
    elseif element == "preheat" then climate.preheat(S.preheat_min); ui.set("hub", hub_panel())
    elseif element == "open_livery" then show("livery", true)
    elseif element == "open_pax" then show("pax", true)
    elseif element == "open_stats" then show("stats", true)
    elseif element == "open_dev" then show("dev", true)
    elseif element == "open_settings" then omsi.plugin.show_settings(true) end
  elseif panel == "stats" then
    if element == "export" then
      stats.save()
      local path = stats.export()
      ui.toast(t("exported", path), { icon = "download", seconds = 8 })
    elseif element == "reset" then
      stats.reset_today()
      ui.set("stats", stats.panel())
    end
  elseif panel == "dev" then
    if devtools.click(element) then ui.set("dev", devtools.panel()) end
  elseif panel == "livery" then
    if livery.click(element) then ui.set("livery", livery.panel()) end
  elseif panel == "pax" then
    if pax.click(element) == "redraw" then ui.set("pax", pax.panel()) end
  elseif panel == "watch" then
    if element == "clear" then devtools.clear_watch(); ui.remove("watch") end
  end
end)

omsi.on("ui_change", function(panel, element, value)
  if panel == "hub" then
    if element == "bus_off" then
      announce.set_bus_disabled(value)
    elseif S[element] ~= nil then
      set(element, value)
      if element == "climate_on" and value then climate.scan(); climate.apply(false) end
      if open.pax and element == "pax_on" then ui.set("pax", pax.panel()) end
    end
    ui.set("hub", hub_panel())
  elseif panel == "stats" and element == "tab" then
    stats.set_tab(value)
    ui.set("stats", stats.panel())
  elseif panel == "pax" then
    local r = pax.change(element, value)
    if r == "redraw" then ui.set("pax", pax.panel()) elseif r == "update" then pax.refresh() end
  elseif panel == "dev" then
    if devtools.change(element, value) then
      local rows, count = devtools.rows()
      ui.update("dev", "list", { rows = rows })
      ui.update("dev", "count", { text = count })
      if element == "kind" then ui.set("dev", devtools.panel()) end
    end
  end
end)

omsi.on("setting", function(key, value)
  S[key] = value
  if key == "language" then
    omsi.storage.set("language", value)
    omsi.storage.save()
    i18n.set(i18n.code_of_name(value))
    S = declare()
  end
  apply()
  draw()
end)

omsi.on("menu_item", function(id)
  if id == "codriver" then show("hub", true) end
end)

---------------------------------------------------------------------------------------------
-- start

omsi.input.hotkey(KEY_HUB, function() show("hub") end)
omsi.input.hotkey(KEY_STATS, function() show("stats") end)
omsi.input.hotkey(KEY_DEV, function() if S.dev_on then show("dev") end end)
omsi.input.hotkey(KEY_LIVERY, function() show("livery") end)
omsi.input.hotkey(KEY_PAX, function() show("pax") end)
if ui.set_menu_item then ui.set_menu_item("codriver", t("menu_label"), "support_agent") end

devtools.start()
stats.start()
climate.start()
planner.start()
pax.start()
livery.start()
announce.start()

if not require("tts").has_full_access() and not omsi.storage.get("told_full_access") then
  omsi.storage.set("told_full_access", true)
  omsi.after(5, function() ui.toast(t("tts_need_full"), { title = "CoDriver", icon = "info", seconds = 12 }) end)
end

omsi.log("CoDriver " .. VERSION .. " on openOMSI " .. (omsi.version or "?") .. ": " .. announce.status())
