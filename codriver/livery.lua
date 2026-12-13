-- livery.lua: another paint for the bus while the game runs.
--
-- openOMSI loads the bus again in the paint chosen (omsi.bus.change) and puts it where the
-- old one stood. The list of paints is not part of the plugin API, so CoDriver reads it as
-- openOMSI does: the .bus file names its model (.cfg), the model's [CTC] names the repaint
-- folder, and every .cti file there has [item] lines whose first value is the paint's name.
-- Reading files outside the plugin needs full access; without it a name can be typed in.

local i18n = require("i18n")

local M = {}
local cache = {}         -- bus file -> list of names
local roots_extra = ""   -- setting: more folders to look in (OMSI 2 folder, mod folders)
local page = 1
local PER_PAGE = 14

local function can_read()
  return omsi.game.has("fs.read") and omsi.game.has("fs.list") and require("tts").has_full_access()
end

function M.can_change()
  if not omsi.game.has("bus.change") then return false, "bus.change" end
  local i = omsi.info()
  if i and i.multiplayer then return false, "lan" end
  return omsi.has_vehicle(), "bus"
end

-- Windows-1252 text of OMSI files as UTF-8 (files already in UTF-8 stay as they are)
local CP1252 = { [128] = 8364, [130] = 8218, [131] = 402, [132] = 8222, [133] = 8230, [134] = 8224, [135] = 8225,
  [136] = 710, [137] = 8240, [138] = 352, [139] = 8249, [140] = 338, [142] = 381, [145] = 8216, [146] = 8217,
  [147] = 8220, [148] = 8221, [149] = 8226, [150] = 8211, [151] = 8212, [152] = 732, [153] = 8482, [154] = 353,
  [155] = 8250, [156] = 339, [158] = 382, [159] = 376 }
function M.to_utf8(s)
  if s:sub(1, 3) == "\239\187\191" then s = s:sub(4) end
  if utf8.len(s) then return s end
  return (s:gsub("[\128-\255]", function(c)
    local b = c:byte()
    return utf8.char(CP1252[b] or b)
  end))
end

local function lines(text)
  local out = {}
  for l in (text .. "\n"):gmatch("(.-)\r?\n") do out[#out + 1] = l end
  return out
end

-- the value lines after each [keyword] (OMSI's cfg format), lower-case keywords
local function keywords(text)
  local ls = lines(M.to_utf8(text))
  local found = {}
  for i, l in ipairs(ls) do
    local k = l:match("^%s*%[([^%]]+)%]")
    if k then
      local vals = {}
      for j = i + 1, math.min(#ls, i + 4) do
        if ls[j]:match("^%s*%[") then break end
        vals[#vals + 1] = ls[j]:gsub("^%s+", ""):gsub("%s+$", "")
      end
      found[#found + 1] = { key = k:lower(), vals = vals }
    end
  end
  return found
end

local function join(a, b)
  if a == "" then return b end
  return (a:gsub("[/\\]+$", "")) .. "/" .. b
end

-- a path below `base`, each part matched without regard to case (Linux and macOS)
local function find(base, rel)
  local cur = base
  for part in rel:gsub("\\", "/"):gmatch("[^/]+") do
    if part == ".." then
      cur = cur:gsub("/[^/]+$", "")
    elseif part ~= "." then
      local direct = join(cur, part)
      if omsi.fs.exists(direct) then
        cur = direct
      else
        local list = omsi.fs.list(cur)
        local hit = nil
        for _, e in ipairs(list or {}) do
          if e.name:lower() == part:lower() then hit = join(cur, e.name) break end
        end
        if not hit then return nil end
        cur = hit
      end
    end
  end
  return cur
end

local function dir_of(path)
  return path:match("^(.*)/[^/]*$") or "."
end

-- the folders the game's files may be under
function M.roots()
  local list, seen = {}, {}
  local function add(p)
    if p and p ~= "" then
      p = p:gsub("\\", "/"):gsub("/+$", "")
      if not seen[p:lower()] and omsi.fs.exists(p) then seen[p:lower()] = true; list[#list + 1] = p end
    end
  end
  for part in roots_extra:gmatch("[^;]+") do add(part:gsub("^%s+", ""):gsub("%s+$", "")) end
  local paths = omsi.fs.paths()
  add(paths.game)
  -- plugins lie in <content root>/plugins/codriver
  if paths.plugin then add((paths.plugin:gsub("\\", "/"):gsub("/[^/]+/?$", ""):gsub("/[^/]+$", ""))) end
  if paths.exe then add(dir_of((paths.exe:gsub("\\", "/")))) end
  return list
end

-- the paint names of a vehicle file (relative to the game folder), sorted as the files are
function M.paints(bus_file)
  if cache[bus_file] then return cache[bus_file] end
  if not can_read() then return {} end
  local names, seen = {}, {}
  for _, root in ipairs(M.roots()) do
    local bus = find(root, bus_file)
    if bus then
      local text = omsi.fs.read(bus) or ""
      local model
      for _, k in ipairs(keywords(text)) do
        if k.key == "model" then model = k.vals[1] break end
      end
      local bus_dir = dir_of(bus)
      local mfile = model and find(bus_dir, model)
      if mfile then
        for _, k in ipairs(keywords(omsi.fs.read(mfile) or "")) do
          if k.key == "ctc" and k.vals[2] then
            -- the repaint folder, in this root and in every other (a repaint as a mod)
            for _, r2 in ipairs(M.roots()) do
              local rel_bus_dir = dir_of(bus_file:gsub("\\", "/"))
              local d = find(r2, join(rel_bus_dir, k.vals[2]))
              local files = d and omsi.fs.list(d) or {}
              for _, e in ipairs(files) do
                if not e.dir and e.name:lower():match("%.cti$") then
                  for _, item in ipairs(keywords(omsi.fs.read(join(d, e.name)) or "")) do
                    local n = item.key == "item" and item.vals[1]
                    if n and n ~= "" and not seen[n:lower()] then
                      seen[n:lower()] = true
                      names[#names + 1] = n
                    end
                  end
                end
              end
            end
          end
        end
      end
      break
    end
  end
  cache[bus_file] = names
  return names
end

function M.apply(name)
  local ok, why = M.can_change()
  if not ok then
    omsi.ui.toast(why == "lan" and i18n.t("livery_lan") or i18n.t("livery_unavailable"), { icon = "warning", seconds = 5 })
    return false
  end
  local file = omsi.bus.file()
  local r, reason = omsi.bus.change(file, name)
  if r then
    omsi.data.last_paint = omsi.data.last_paint or {}
    omsi.data.last_paint[file] = name
    omsi.ui.toast(i18n.t("livery_done", name), { icon = "format_paint", seconds = 5 })
  else
    omsi.ui.toast(tostring(reason), { icon = "warning", seconds = 5 })
  end
  return r
end

function M.panel()
  local t = i18n.t
  local ch = {
    { type = "row", children = {
      { type = "icon", name = "format_paint", color = "#FFB74D" },
      { type = "text", text = t("livery_title"), size = 16, weight = "bold", grow = true },
      { type = "button", id = "close", icon = "close" },
    } },
  }
  local ok, why = M.can_change()
  if not ok then
    ch[#ch + 1] = { type = "text", text = why == "lan" and t("livery_lan") or why == "bus" and t("no_bus") or t("livery_unavailable"), size = 12 }
    return { anchor = "center", width = 420, draggable = true, accent = "#FFB74D", children = ch }
  end
  local file = omsi.bus.file()
  ch[#ch + 1] = { type = "text", text = omsi.vehicle() or file, size = 12, color = "#B8B8B8", wrap = false }
  local list = M.paints(file)
  if #list == 0 then
    ch[#ch + 1] = { type = "box", color = "#FFB74D", children = {
      { type = "text", size = 12, text = can_read() and t("livery_none") or t("livery_need_full") } } }
  else
    local pages = math.max(1, math.ceil(#list / PER_PAGE))
    if page > pages then page = pages end
    local last = omsi.data.last_paint and omsi.data.last_paint[file]
    for i = (page - 1) * PER_PAGE + 1, math.min(#list, page * PER_PAGE) do
      ch[#ch + 1] = { type = "button", id = "paint_" .. i, text = list[i], icon = list[i] == last and "check" or "palette" }
    end
    if pages > 1 then
      ch[#ch + 1] = { type = "row", children = {
        { type = "button", id = "prev", icon = "chevron_left" },
        { type = "text", text = string.format("%d / %d  (%d)", page, pages, #list), align = "center", grow = true, size = 12 },
        { type = "button", id = "next", icon = "chevron_right" },
      } }
    end
  end
  ch[#ch + 1] = { type = "input", id = "name", placeholder = t("livery_type"), max = 80 }
  ch[#ch + 1] = { type = "text", text = t("livery_note"), size = 11, color = "#9A9A9A" }
  return { anchor = "center", width = 420, draggable = true, accent = "#FFB74D", children = ch }
end

-- returns true when the panel should be drawn again
function M.click(element)
  if element == "prev" then page = math.max(1, page - 1); return true end
  if element == "next" then page = page + 1; return true end
  local i = element and tonumber(element:match("^paint_(%d+)$"))
  if i then
    local name = M.paints(omsi.bus.file())[i]
    if name then M.apply(name) end
    return true
  end
  if element == "name" then
    local v = omsi.ui.value("livery", "name")
    if v and v:match("%S") then M.apply((v:gsub("^%s+", ""):gsub("%s+$", ""))) end
    return true
  end
  return false
end

function M.configure(c)
  roots_extra = c.roots or ""
  cache = {}
end

function M.start()
  omsi.on("vehicle", function() page = 1 end)
end

return M
