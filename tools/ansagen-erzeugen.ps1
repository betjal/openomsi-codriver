# ansagen-erzeugen.ps1 - Haltestellenansagen ohne Vollzugriff erzeugen (Windows)
#
# CoDriver schreibt jede Haltestelle, für die es keine Ansage abspielen konnte, in
#   plugins\codriver\data\missing_stops.txt
# Dieses Skript macht daraus WAV-Dateien in plugins\codriver\data\stops\, die CoDriver dann
# ohne Vollzugriff abspielt.
#
# Am einfachsten: das Skript in den Ordner plugins\codriver legen, dann Rechtsklick >
# "Mit PowerShell ausführen". Oder von überall:
#   powershell -ExecutionPolicy Bypass -File .\ansagen-erzeugen.ps1 -Plugin "C:\...\plugins\codriver"
#
# Optionen:
#   -Sprache de-DE      (en-GB, fr-FR, pl-PL ...)
#   -Vorlage "Nächster Halt: {0}."
#   -Stimme "Hedda"     (Teil des Namens einer installierten Windows-Stimme)
#   -Neu                vorhandene Dateien überschreiben

param(
  [string]$Plugin = "",
  [string]$Sprache = "de-DE",
  [string]$Vorlage = "Nächster Halt: {0}.",
  [string]$Stimme = "",
  [int]$Tempo = 0,
  [switch]$Neu
)

$ErrorActionPreference = 'Stop'
# der Plugin-Ordner: angegeben, der Ordner des Skripts oder der darüber (main.lua liegt darin)
$plugin = $null
foreach ($kandidat in @($Plugin, $PSScriptRoot, (Split-Path -Parent $PSScriptRoot))) {
  if ($kandidat -and (Test-Path (Join-Path $kandidat 'main.lua'))) { $plugin = $kandidat; break }
}
if (-not $plugin) {
  $plugin = Read-Host "Pfad zum Ordner plugins\codriver"
  if (-not (Test-Path (Join-Path $plugin 'main.lua'))) { Write-Host "Dort liegt kein CoDriver (main.lua fehlt)."; exit 1 }
}
$data = Join-Path $plugin 'data'
$liste = Join-Path $data 'missing_stops.txt'
$ziel = Join-Path $data 'stops'
$aussprache = Join-Path $data 'aussprache.txt'

if (-not (Test-Path $liste)) {
  Write-Host "Keine Liste gefunden: $liste"
  Write-Host "Erst einmal mit CoDriver fahren, dann dieses Skript wieder starten."
  exit 1
}
New-Item -ItemType Directory -Force -Path $ziel | Out-Null

# Aussprache wie im Plugin: "Hbf = Hauptbahnhof"
$ersatz = @(@('Hbf','Hauptbahnhof'), @('Bhf','Bahnhof'), @('Bf','Bahnhof'), @('Str','Straße'), @('Pl','Platz'), @('ZOB','Zentraler Omnibusbahnhof'))
if (Test-Path $aussprache) {
  foreach ($z in Get-Content -Encoding UTF8 $aussprache) {
    if ($z -match '^\s*#') { continue }
    if ($z -match '^\s*(.+?)\s*=\s*(.*?)\s*$') { $ersatz = @(,@($Matches[1], $Matches[2])) + $ersatz }
  }
}

function Gesprochen([string]$name) {
  $s = $name -replace '\s*\[[^\]]*\]', '' -replace '_', ' '
  foreach ($e in $ersatz) {
    if ($s -eq $e[0]) { return $e[1] }
    $s = [regex]::Replace($s, '(?<![\p{L}\p{N}])' + [regex]::Escape($e[0]) + '\.?(?![\p{L}\p{N}])', $e[1])
  }
  $s = [regex]::Replace($s, '(\p{L})str\.', '$1straße')
  return ($s -replace '\s+', ' ').Trim()
}

# derselbe Dateiname wie im Plugin (tts.lua, safe_name)
function Dateiname([string]$name) {
  $s = $name -replace '[/\\:\*\?"<>\|]', ' ' -replace '\s+', ' '
  return $s.Trim()
}

Add-Type -AssemblyName System.Speech
$synth = New-Object System.Speech.Synthesis.SpeechSynthesizer
$stimmen = $synth.GetInstalledVoices() | Where-Object { $_.Enabled }
$wahl = $null
if ($Stimme) { $wahl = $stimmen | Where-Object { $_.VoiceInfo.Name -like "*$Stimme*" } | Select-Object -First 1 }
if (-not $wahl) { $wahl = $stimmen | Where-Object { $_.VoiceInfo.Culture.Name -eq $Sprache } | Select-Object -First 1 }
if ($wahl) { $synth.SelectVoice($wahl.VoiceInfo.Name); Write-Host "Stimme: $($wahl.VoiceInfo.Name)" }
else { Write-Host "Keine Stimme für $Sprache installiert, nehme die Standardstimme." }
$synth.Rate = $Tempo
$format = New-Object System.Speech.AudioFormat.SpeechAudioFormatInfo(22050, [System.Speech.AudioFormat.AudioBitsPerSample]::Sixteen, [System.Speech.AudioFormat.AudioChannel]::Mono)

$n = 0
foreach ($name in Get-Content -Encoding UTF8 $liste | Sort-Object -Unique) {
  if (-not $name.Trim()) { continue }
  $datei = Join-Path $ziel ((Dateiname $name) + '.wav')
  if ((Test-Path -LiteralPath $datei) -and -not $Neu) { continue }
  $text = [string]::Format($Vorlage, (Gesprochen $name))
  $synth.SetOutputToWaveFile($datei, $format)
  $synth.Speak($text)
  $synth.SetOutputToNull()
  Write-Host "  $name  ->  $text"
  $n++
}
$synth.Dispose()
Write-Host "$n Ansagen erzeugt in $ziel"
