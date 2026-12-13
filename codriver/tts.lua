-- tts.lua: turns a text into a WAV file in the data folder, once, and keeps it.
--
-- Order of sources for a text:
--   1. a recording of your own: data/stops/<name>.wav (any plugin, no full access needed)
--   2. the cache: data/tts/<hash>.wav made earlier
--   3. the system's speech engine (needs full access):
--        Windows: SAPI through PowerShell (System.Speech), voices of Windows
--        macOS:   say
--        Linux:   espeak-ng, espeak or pico2wave
-- The text reaches PowerShell through an environment variable, never through the command
-- line, so a stop name cannot run code.

local M = {}

M.backend = nil      -- "windows", "macos", "linux-espeak-ng", "linux-espeak", "linux-pico", or nil
M.queue = {}         -- texts waiting to be made: { text, lang, file }
M.busy = false
M.failed = {}        -- file -> true: do not try again this session
M.missing = {}       -- texts that could not be spoken (for missing_stops.txt)

local opts = { voice = "", rate = 0 }

-- FNV-1a, 32 bit: a short stable file name for a text
local function hash(s)
  local h = 2166136261
  for i = 1, #s do
    h = h ~ s:byte(i)
    h = (h * 16777619) & 0xFFFFFFFF
  end
  return string.format("%08x", h)
end

-- a file name made of a stop name: letters, digits, spaces, - and _
function M.safe_name(s)
  s = s:gsub("[/\\:%*%?\"<>|]", " "):gsub("%s+", " ")
  s = s:gsub("^%s+", ""):gsub("%s+$", "")
  return s
end

local function has(name)
  return omsi.game and omsi.game.has and omsi.game.has(name)
end

-- plugin.full_access() gives {has, status, fingerprint}
function M.has_full_access()
  if not omsi.plugin.full_access then return false end
  local ok, fa = pcall(omsi.plugin.full_access)
  if not ok then return false end
  if type(fa) == "table" then return fa.has == true end
  return fa == true
end

local function full_access()
  return M.has_full_access() and has("system.spawn")
end

local function exec(cmd, args)
  local ok, r = pcall(omsi.system.exec, cmd, { args = args })
  return ok and r and r.ok and r.code == 0
end

-- Which engine this computer has. Runs once, at start, with full access only.
function M.detect()
  M.backend = nil
  if not full_access() then return nil end
  local info = omsi.system.info()
  local os_name = (info and info.os or ""):lower()
  if os_name:find("windows") then
    M.backend = "windows"
  elseif os_name:find("mac") or os_name:find("darwin") then
    M.backend = "macos"
  else
    if exec("espeak-ng", { "--version" }) then
      M.backend = "linux-espeak-ng"
    elseif exec("espeak", { "--version" }) then
      M.backend = "linux-espeak"
    elseif exec("sh", { "-c", "command -v pico2wave" }) then
      M.backend = "linux-pico"
    end
  end
  return M.backend
end

function M.configure(o)
  opts.voice = o.voice or ""
  opts.rate = math.max(-5, math.min(5, math.floor(o.rate or 0)))
end

-- One PowerShell for many texts: CODRIVER_JOBS holds "<wav path>\t<text>" lines, so a whole
-- trip is made in one go (one short console window at most, at the start of the trip).
local PS = [[
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Speech
$s = New-Object System.Speech.Synthesis.SpeechSynthesizer
$voices = $s.GetInstalledVoices() | Where-Object { $_.Enabled }
$pick = $null
if ($env:CODRIVER_VOICE) { $pick = $voices | Where-Object { $_.VoiceInfo.Name -like ('*' + $env:CODRIVER_VOICE + '*') } | Select-Object -First 1 }
if (-not $pick) { $pick = $voices | Where-Object { $_.VoiceInfo.Culture.Name -eq $env:CODRIVER_CULTURE } | Select-Object -First 1 }
if (-not $pick) { $two = $env:CODRIVER_CULTURE.Substring(0,2); $pick = $voices | Where-Object { $_.VoiceInfo.Culture.TwoLetterISOLanguageName -eq $two } | Select-Object -First 1 }
if ($pick) { $s.SelectVoice($pick.VoiceInfo.Name) }
$s.Rate = [int]$env:CODRIVER_RATE
$fmt = New-Object System.Speech.AudioFormat.SpeechAudioFormatInfo(22050, [System.Speech.AudioFormat.AudioBitsPerSample]::Sixteen, [System.Speech.AudioFormat.AudioChannel]::Mono)
foreach ($line in ($env:CODRIVER_JOBS -split "`n")) {
  $parts = $line -split "`t", 2
  if ($parts.Count -lt 2) { continue }
  $tmp = $parts[0] + '.part'
  $s.SetOutputToWaveFile($tmp, $fmt)
  $s.Speak($parts[1])
  $s.SetOutputToNull()
  Move-Item -Force -LiteralPath $tmp -Destination $parts[0]
}
$s.Dispose()
]]

local MAC_VOICE = { de = "Anna", en = "Daniel", fr = "Thomas", pl = "Zosia" }
local ESPEAK_LANG = { de = "de", en = "en-gb", fr = "fr-fr", pl = "pl" }
local PICO_LANG = { de = "de-DE", en = "en-GB", fr = "fr-FR", pl = nil }

-- The command for some texts (Windows: all of them, else the first). Returns cmd, options.
local function command(jobs, culture)
  local job = jobs[1]
  local out = omsi.files.dir() .. "/" .. job.file
  if M.backend == "windows" then
    local lines = {}
    for _, j in ipairs(jobs) do
      local path = (omsi.files.dir() .. "/" .. j.file):gsub("/", "\\")
      lines[#lines + 1] = path .. "\t" .. j.text:gsub("[\t\r\n]", " ")
    end
    return "powershell", { args = { "-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden", "-ExecutionPolicy", "Bypass", "-Command", PS },
      env = { CODRIVER_JOBS = table.concat(lines, "\n"), CODRIVER_CULTURE = culture,
              CODRIVER_VOICE = opts.voice, CODRIVER_RATE = tostring(opts.rate) } }
  end
  -- macOS and Linux: the engine writes <out>.part.wav, then it is renamed, through sh with
  -- the paths and the text as separate arguments ("$1", "$@"), never inside the script
  local part = out .. ".part.wav"
  local prog, args
  if M.backend == "macos" then
    local voice = opts.voice ~= "" and opts.voice or MAC_VOICE[job.lang]
    prog = "say"
    args = { "-r", tostring(175 + opts.rate * 20), "--data-format=LEI16@22050", "-o", part }
    if voice then table.insert(args, 1, voice); table.insert(args, 1, "-v") end
    args[#args + 1] = job.text
  elseif M.backend == "linux-espeak-ng" or M.backend == "linux-espeak" then
    prog = M.backend == "linux-espeak-ng" and "espeak-ng" or "espeak"
    local voice = opts.voice ~= "" and opts.voice or ESPEAK_LANG[job.lang] or "de"
    args = { "-v", voice, "-s", tostring(160 + opts.rate * 15), "-w", part, job.text }
  elseif M.backend == "linux-pico" then
    prog = "pico2wave"
    args = { "-l", PICO_LANG[job.lang] or "en-GB", "-w", part, job.text }
  else
    return nil
  end
  local sh = { "-c", 'out="$1"; shift; "$@" && mv -f "$out.part.wav" "$out"', "sh", out, prog }
  for _, a in ipairs(args) do sh[#sh + 1] = a end
  return "sh", { args = sh }
end

local function pump()
  if M.busy or #M.queue == 0 or not M.backend then return end
  -- what is still to make; Windows takes up to 60 texts of one language at once
  local jobs = {}
  while #M.queue > 0 do
    local j = M.queue[1]
    if omsi.files.exists(j.file) then
      table.remove(M.queue, 1)
      if j.done then j.done(true) end
    elseif #jobs == 0 or (M.backend == "windows" and #jobs < 60 and j.culture == jobs[1].culture) then
      jobs[#jobs + 1] = table.remove(M.queue, 1)
    else
      break
    end
  end
  if #jobs == 0 then return end
  local cmd, o = command(jobs, jobs[1].culture or "de-DE")
  if not cmd then return end
  M.busy = true
  omsi.files.mkdir("tts")
  omsi.system.spawn(cmd, o, function(r)
    M.busy = false
    for _, job in ipairs(jobs) do
      local ok = omsi.files.exists(job.file)
      if not ok then
        M.failed[job.file] = true
        if job.own then M.missing[job.own] = true end
        omsi.warn("CoDriver: speech failed for \"" .. job.text .. "\": " .. tostring(r and (r.stderr or r.error) or "?"))
      end
      if job.done then job.done(ok) end
    end
    pump()
  end)
end

-- The cache file for a text (relative to the data folder).
function M.cache_file(text, lang)
  return "tts/" .. lang .. "_" .. hash(lang .. "|" .. opts.voice .. "|" .. opts.rate .. "|" .. text) .. ".wav"
end

-- The path for audio.play (relative to the plugin folder) of a text that is ready, or nil.
-- `own` is a stop name whose own recording (data/stops/<own>.wav) wins.
function M.ready(text, lang, own)
  if own then
    local f = "stops/" .. M.safe_name(own) .. ".wav"
    if omsi.files.exists(f) then return "data/" .. f end
  end
  local f = M.cache_file(text, lang)
  if omsi.files.exists(f) then return "data/" .. f end
  return nil
end

-- Asks for a text to be made in the background. done(ok) is called when it is.
function M.prepare(text, lang, culture, own, done)
  if M.ready(text, lang, own) then
    if done then done(true) end
    return true
  end
  local file = M.cache_file(text, lang)
  if not M.backend or M.failed[file] then
    if own then M.missing[own] = true end
    if done then done(false) end
    return false
  end
  for _, j in ipairs(M.queue) do
    if j.file == file then
      if done then
        local before = j.done
        j.done = function(ok) if before then before(ok) end done(ok) end
      end
      return true
    end
  end
  M.queue[#M.queue + 1] = { text = text, lang = lang, culture = culture, file = file, own = own, done = done }
  -- gather the texts asked for in this frame, then make them together
  if not M.armed then
    M.armed = true
    omsi.after(0.2, function() M.armed = false; pump() end)
  end
  return true
end

-- Writes the stop names that had no sound, for tools/ansagen-erzeugen.ps1 or your own recordings.
function M.write_missing()
  local names = {}
  for k in pairs(M.missing) do names[#names + 1] = k end
  if #names == 0 then return false end
  table.sort(names)
  local old = omsi.files.read("missing_stops.txt") or ""
  local seen = {}
  for line in old:gmatch("[^\r\n]+") do seen[line] = true end
  local add = {}
  for _, n in ipairs(names) do
    if not seen[n] then add[#add + 1] = n end
  end
  if #add > 0 then
    omsi.files.append("missing_stops.txt", table.concat(add, "\n") .. "\n")
  end
  return #add > 0
end

function M.clear_cache()
  local list = omsi.files.list("tts") or {}
  for _, e in ipairs(list) do
    if not e.dir then omsi.files.delete("tts/" .. e.name) end
  end
end

return M
