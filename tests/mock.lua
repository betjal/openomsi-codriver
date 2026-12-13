-- A small openOMSI for tests. Only names of the official registry exist on `omsi`;
-- any other name raises an error, so a misspelt or invented call is found.
local REG, EVENTS, DATA, PLUGIN = ...   -- set of function names, set of events, data dir, plugin dir

local W = {
  now = 0, clock = 7 * 3600, date = { year = 2026, month = 12, day = 14, weekday = 1, day_of_year = 348 },
  handlers = {}, timers = {}, next_id = 1, log = {}, toasts = {}, panels = {}, sounds = {},
  storage = {}, settings = {}, cars = 120, people = 1.0, vars = { Velocity = 0, Cabinair_Temp = 2,
  engine_temperature = 20, door_0 = 0, kmcounter_km = 0 }, strs = { IBIS_terminus_name = "Hauptbahnhof" },
  speed = 0, has_bus = true, spawned = {}, full = true, multiplayer = false, typing = false,
}
W.stops = {
  { number = 1, name = "Rathaus", id = 11, arrival = 25200, departure = 25200, stops = true },
  { number = 2, name = "Markt [2]", id = 12, arrival = 25320, departure = 25320, stops = true },
  { number = 3, name = "Bahnhofstr.", id = 13, arrival = 25440, departure = 25440, stops = false },
  { number = 4, name = "Schillerplatz", id = 14, arrival = 25560, departure = 25560, stops = true },
  { number = 5, name = "Hbf", id = 15, arrival = 25700, departure = 25700, stops = true },
}
W.next = 1

local function emit(name, ...)
  for _, fn in ipairs(W.handlers[name] or {}) do fn(...) end
  if _G["on_" .. name] then _G["on_" .. name](...) end
end
W.emit = emit

local function timer(sec, fn, every)
  local id = W.next_id; W.next_id = id + 1
  W.timers[id] = { at = W.now + sec, fn = fn, every = every and sec }
  return id
end

function W.advance(seconds, step)
  step = step or 0.1
  local tEnd = W.now + seconds
  while W.now < tEnd - 1e-9 do
    W.now = W.now + step
    local old_min = W.clock // 60
    W.clock = W.clock + step
    W.vars.Velocity = W.speed
    emit("frame", step)
    if W.clock // 60 ~= old_min then emit("minute", (W.clock // 3600) % 24, (W.clock // 60) % 60) end
    local due = {}
    for id, t in pairs(W.timers) do if t.at <= W.now + 1e-9 then due[#due + 1] = id end end
    table.sort(due)
    for _, id in ipairs(due) do
      local t = W.timers[id]
      if t then
        if t.every then t.at = t.at + t.every else W.timers[id] = nil end
        t.fn()
      end
    end
    -- finished speech jobs
    local s = W.spawned
    W.spawned = {}
    for _, j in ipairs(s) do j() end
  end
end

local function strict(prefix, t)
  return setmetatable(t, { __index = function(_, k)
    error("omsi." .. prefix .. k .. " does not exist in openOMSI's API", 2)
  end })
end

local impl = {
  on = function(ev, fn)
    if not EVENTS[ev] then error("unknown event " .. ev) end
    W.handlers[ev] = W.handlers[ev] or {}; table.insert(W.handlers[ev], fn); return fn end,
  after = function(s, fn) return timer(s, fn, false) end,
  every = function(s, fn) return timer(s, fn, true) end,
  cancel = function(id) local had = W.timers[id] ~= nil; W.timers[id] = nil; return had end,
  log = function(...) local p = {} for i = 1, select("#", ...) do p[#p + 1] = tostring((select(i, ...))) end W.log[#W.log + 1] = table.concat(p, " ") end,
  warn = function(...) W.log[#W.log + 1] = "WARN " .. tostring((...)) end,
  has_vehicle = function() return W.has_bus end,
  vehicle = function() return W.has_bus and "MAN NL202" or nil end,
  speed = function() return W.speed end,
  var = function(n) return W.vars[n] end,
  set_var = function(n, v) assert(type(v) == "number"); if W.vars[n] == nil then return false end W.vars[n] = v; return true end,
  str = function(n) return W.strs[n] end,
  set_str = function(n, v) if W.strs[n] == nil then return false end W.strs[n] = v; return true end,
  sys = function(n) if n == "Time" then return W.clock end return 0 end,
  vars = function(kind) local l = {} for k in pairs(kind == "str" and W.strs or W.vars) do l[#l + 1] = k end table.sort(l) return l end,
  info = function() return { map = "Grundorf", multiplayer = W.multiplayer } end,
  info_value = function(k) if k == "map" then return "Grundorf" end end,
  ["bus.file"] = function() return "Vehicles/MAN_NL202/MAN_NL202.bus" end,
  ["bus.doors_open"] = function() return W.vars.door_0 > 0 end,
  ["duty.active"] = function() return true end,
  ["duty.at_stop"] = function() return W.atstop == true end,
  ["duty.stops"] = function() local l = {} for i, s in ipairs(W.stops) do l[i] = s end return l end,
  ["duty.get"] = function()
    return { line = "5", tour = "1", trip = 1, terminus = "Hbf", next_stop = W.stops[W.next], at_stop = W.atstop, trip_done = W.next > #W.stops, delay = 30 }
  end,
  ["world.date"] = function() return W.date end,
  ["world.time"] = function() return W.clock % 86400 end,
  ["traffic.density"] = function() return W.cars, 0.8 end,
  ["traffic.set_density"] = function(c) assert(math.type(c) == "integer", "cars must be integer"); W.cars = c; return true end,
  ["people.density"] = function() return W.people end,
  ["people.set_density"] = function(v) W.people = v; return true end,
  ["audio.play"] = function(file, o)
    local f = io.open(PLUGIN .. "/" .. file, "rb")
    if not f then return nil, "no file \"" .. file .. "\"" end
    f:close(); W.sounds[#W.sounds + 1] = { file = file, t = W.now, vol = o and o.volume }; return #W.sounds end,
  ["audio.stop_all"] = function() end,
  ["ui.set"] = function(id, p)
    local TYPES = { text = 1, icon = 1, row = 1, bar = 1, badge = 1, box = 1, stops = 1, divider = 1, map = 1, space = 1, button = 1, image = 1, checkbox = 1, slider = 1, input = 1, tabs = 1, chart = 1, table = 1 }
    local count = 0
    local function walk(list, path, depth)
      assert(depth <= 8, path .. ": too deep")
      for i, e in ipairs(list) do
        if e then
          count = count + 1
          assert(TYPES[e.type], path .. "[" .. i .. "]: unknown type " .. tostring(e.type))
          if e.type == "text" then assert(type(e.text) == "string" and #e.text <= 500, path .. "[" .. i .. "].text") end
          if e.type == "button" or e.type == "checkbox" or e.type == "input" or e.type == "tabs" then assert(e.id, path .. "[" .. i .. "]: id required") end
          if e.type == "table" then
            for _, r in ipairs(e.rows) do for _, c in ipairs(r) do assert(type(c) == "string" or type(c) == "table", "table cell must be text") end end
          end
          if e.type == "chart" then assert(#e.values >= 1 and #e.values <= 512) end
          if e.children then walk(e.children, path .. "[" .. i .. "]", depth + 1) end
        end
      end
    end
    walk(p.children or {}, id, 1)
    assert(count <= 200, "too many elements")
    W.panels[id] = p; return true end,
  ["ui.remove"] = function(id) local had = W.panels[id] ~= nil; W.panels[id] = nil; return had end,
  ["ui.update"] = function(id, el, v) if not W.panels[id] then return false, "no panel" end return true end,
  ["ui.focus"] = function(on) W.focus = on; return on end,
  ["ui.toast"] = function(text, o) W.toasts[#W.toasts + 1] = text; return true end,
  ["ui.value"] = function(p, e) return W.values and W.values[e] end,
  ["ui.set_menu_item"] = function(id, label, icon) assert(#label <= 40); W.menu = label; return true end,
  ["input.hotkey"] = function(keys, fn) W.hotkeys = W.hotkeys or {}; W.hotkeys[keys] = fn; return 1 end,
  ["plugin.settings"] = function(list, title)
    assert(#list <= 40, "at most 40 settings")
    local seen = {}
    for _, s in ipairs(list) do
      assert(not seen[s.key], "duplicate key " .. s.key); seen[s.key] = true
      if s.type == "choice" then
        local ok = false
        for _, c in ipairs(s.choices) do if c == s.default then ok = true end end
        assert(ok, s.key .. ": default not among choices")
      end
      if W.settings[s.key] == nil then W.settings[s.key] = s.default end
    end
    local r = {} for k, v in pairs(W.settings) do r[k] = v end return r end,
  ["plugin.set_setting"] = function(k, v) W.settings[k] = v; return true end,
  ["plugin.show_settings"] = function() W.settings_shown = true; return true end,
  ["plugin.full_access"] = function() return { has = W.full, status = W.full and "granted" or "denied", fingerprint = "x" } end,
  ["storage.get"] = function(k) return W.storage[k] end,
  ["storage.set"] = function(k, v) W.storage[k] = v end,
  ["storage.save"] = function() end,
  ["files.dir"] = function() return DATA end,
  ["files.read"] = function(p) local f = io.open(DATA .. "/" .. p, "rb"); if not f then return nil, "no file" end local s = f:read("a"); f:close(); return s end,
  ["files.write"] = function(p, d) os.execute("mkdir -p '" .. DATA .. "/" .. (p:match("(.*)/") or ".") .. "'"); local f = assert(io.open(DATA .. "/" .. p, "wb")); f:write(d); f:close(); return true end,
  ["files.append"] = function(p, d) local f = assert(io.open(DATA .. "/" .. p, "ab")); f:write(d); f:close(); return true end,
  ["files.exists"] = function(p) local f = io.open(DATA .. "/" .. p, "rb"); if f then f:close() return true end return false end,
  ["files.mkdir"] = function(p) os.execute("mkdir -p '" .. DATA .. "/" .. p .. "'"); return true end,
  ["files.delete"] = function(p) return os.remove(DATA .. "/" .. p) ~= nil end,
  ["files.list"] = function(dir) local l = {} for _, n in ipairs(py_list(DATA .. "/" .. (dir or ""))) do l[#l + 1] = { name = n, dir = false, size = 1 } end return l end,
  ["game.has"] = function(n) return REG[n] == true end,
  ["game.settings"] = function() return { ui_language = "de" } end,
  ["system.info"] = function() return { os = W.os or "windows", arch = "x86_64" } end,
  ["system.exec"] = function(cmd, o) return { ok = true, code = 0, stdout = "", stderr = "" } end,
  ["system.spawn"] = function(cmd, o, done)
    W.commands = W.commands or {}
    local outs = {}
    if cmd == "powershell" then
      assert(o.env.CODRIVER_JOBS and not o.env.CODRIVER_TEXT)
      for line in o.env.CODRIVER_JOBS:gmatch("[^\n]+") do
        local path, text = line:match("^(.-)\t(.*)$")
        outs[#outs + 1] = path:gsub("\\", "/")
        W.commands[#W.commands + 1] = { cmd = cmd, text = text, culture = o.env.CODRIVER_CULTURE }
      end
    else
      assert(cmd == "sh" and o.args[1] == "-c" and o.args[3] == "sh")
      outs[1] = o.args[4]
      W.commands[#W.commands + 1] = { cmd = o.args[5], text = o.args[#o.args] }
    end
    W.calls = (W.calls or 0) + 1
    -- like the real engine: the WAVs appear, the callback comes in a later frame
    W.spawned[#W.spawned + 1] = function()
      for _, out in ipairs(outs) do local f = io.open(out, "wb"); if f then f:write("RIFF"); f:close() end end
      done({ ok = true, code = 0, stdout = "", stderr = "" })
    end
    return 1 end,
  ["fmt.money"] = function(v) return string.format("%.2f €", v) end,
  clock = function() local c = math.floor(W.clock % 86400) return string.format("%02d:%02d:%02d", c // 3600, (c // 60) % 60, c % 60) end,
  info = function() return { map = "Grundorf", multiplayer = W.multiplayer } end,
  ["bus.change"] = function(file, paint) W.changed = { file = file, paint = paint }; return true end,
  ["fs.paths"] = function() return { game = W.omsi_root, plugin = PLUGIN, data = DATA, exe = "/opt/openomsi/openomsi" } end,
  ["fs.exists"] = function(p) return py_exists(p) end,
  ["fs.read"] = function(p) local f = io.open(p, "rb"); if not f then return nil, "no file" end local s = f:read("a"); f:close(); return s end,
  ["fs.list"] = function(p)
    local l = {}
    for _, n in ipairs(py_list(p)) do l[#l + 1] = { name = n, path = p .. "/" .. n, dir = py_isdir(p .. "/" .. n), size = 1 } end
    return l end,
}

local json = {}
-- tiny JSON for tests
function json.encode(v)
  local t = type(v)
  if t == "table" then
    if #v > 0 or next(v) == nil then
      local p = {} for _, x in ipairs(v) do p[#p + 1] = json.encode(x) end return "[" .. table.concat(p, ",") .. "]" end
    local p = {} for k, x in pairs(v) do p[#p + 1] = string.format("%q", tostring(k)) .. ":" .. json.encode(x) end
    return "{" .. table.concat(p, ",") .. "}"
  elseif t == "string" then return string.format("%q", v)
  elseif t == "number" then return string.format("%.17g", v)
  elseif t == "boolean" then return tostring(v) end
  return "null"
end
function json.decode(s)
  s = s:gsub('"([^"]-)"%s*:', '["%1"]='):gsub("%[%]", "{}"):gsub("%[", "{"):gsub("%]", "}"):gsub("{\"", "{\""):gsub("null", "nil")
  s = s:gsub("{(%b\"\")=", "{[%1]="):gsub("%[{", "[")
  return load("return " .. s)()
end
impl["json.encode"] = json.encode
impl["json.decode"] = json.decode

-- build omsi with only registry names
local omsi = { data = {}, version = "0.3-test", name = "codriver" }
local groups = {}
for name in pairs(REG) do
  local g, f = name:match("^([%w_]+)%.([%w_]+)$")
  local fn = impl[name] or function() error("mock: " .. name .. " not modelled", 2) end
  if g then
    groups[g] = groups[g] or {}
    groups[g][f] = fn
  else
    omsi[name] = fn
  end
end
groups.json = { encode = json.encode, decode = json.decode }
groups.ui = groups.ui or {}
groups.ui.version = 8
for g, t in pairs(groups) do omsi[g] = strict(g .. ".", t) end
omsi.save = function() end
_G.omsi = strict("", omsi)
_G.W = W
return W
