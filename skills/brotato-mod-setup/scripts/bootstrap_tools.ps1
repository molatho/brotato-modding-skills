# Find the Brotato install, fetch pinned modding tools, and copy steam_data.json.
#
# Usage:
#   bootstrap_tools.ps1 [workspace] [-GameDir <Brotato folder>]
#
# Outputs:
#   <workspace>/.tools/gdre/          GDRE Tools v2.7.4 (pinned)
#   <workspace>/.tools/godotsteam/    GodotSteam v3.28 (pinned)
#   <workspace>/.game/steam_data.json copied from the Brotato install
#
# Exit codes: 0 success, 1 validation failure, 2 usage/IO error.
# Windows PowerShell 5.1 compatible. On non-Windows hosts use bootstrap_tools.py or .sh.

[CmdletBinding()]
param(
    [Parameter(Position = 0)][string]$Workspace = '.',
    [string]$GameDir = ''
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$AppId = '1942280'
$GdreVersion = 'v2.7.4'
$GodotSteamVersion = 'v3.28'
$GdreZip = 'GDRE_tools-v2.7.4-windows.zip'
$GdreUrl = 'https://github.com/GDRETools/gdsdecomp/releases/download/v2.7.4/GDRE_tools-v2.7.4-windows.zip'
$GdreHash = 'af24c563eee501effb194d83595de64696c32547b2246034dbfb891a24bfa0ad'
$GodotSteamZip = 'win64-g36-s161-gs328.zip'
$GodotSteamUrl = 'https://codeberg.org/godotsteam/godotsteam/releases/download/v3.28/win64-g36-s161-gs328.zip'
$GodotSteamHash = '48a793803ccafc5c310c129543420c195ef1c2648f46285584a258490309ffde'
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

if ($env:OS -ne 'Windows_NT') {
    Write-Host 'ERROR: bootstrap_tools.ps1 targets Windows; use bootstrap_tools.py or bootstrap_tools.sh on this host'
    exit 2
}

function Get-SteamRoots {
    $roots = New-Object System.Collections.Generic.List[string]
    $candidates = @()
    try {
        $props = Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction Stop
        if ($props.SteamPath) { $candidates += $props.SteamPath }
    }
    catch { }
    try {
        $props = Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam' -ErrorAction Stop
        if ($props.InstallPath) { $candidates += $props.InstallPath }
    }
    catch { }
    $candidates += 'C:\Program Files (x86)\Steam'
    $candidates += 'C:\Program Files\Steam'
    $seen = @{}
    foreach ($candidate in $candidates) {
        if (-not $candidate) { continue }
        $expanded = [Environment]::ExpandEnvironmentVariables($candidate)
        $key = $expanded.ToLowerInvariant()
        if (-not $seen.ContainsKey($key)) {
            $seen[$key] = $true
            $roots.Add($expanded)
        }
    }
    return $roots
}

function Get-LibraryPaths([string]$SteamRoot) {
    $libraries = @($SteamRoot)
    $vdf = Join-Path $SteamRoot 'steamapps\libraryfolders.vdf'
    if (Test-Path -LiteralPath $vdf -PathType Leaf) {
        $text = Get-Content -LiteralPath $vdf -Raw -Encoding UTF8
        foreach ($match in [regex]::Matches($text, '"path"\s+"([^"]+)"')) {
            $libraries += ($match.Groups[1].Value.Replace('\\', '\'))
        }
        foreach ($match in [regex]::Matches($text, '(?m)^\s*"\d+"\s+"([^"]+)"\s*$')) {
            $libraries += ($match.Groups[1].Value.Replace('\\', '\'))
        }
    }
    $unique = @()
    $seen = @{}
    foreach ($library in $libraries) {
        $key = $library.ToLowerInvariant()
        if (-not $seen.ContainsKey($key)) {
            $seen[$key] = $true
            $unique += $library
        }
    }
    return $unique
}

function Find-GameDir {
    if ($GameDir) {
        if (Test-Path -LiteralPath (Join-Path $GameDir 'Brotato.pck') -PathType Leaf) { return $GameDir }
        return $null
    }
    foreach ($root in @(Get-SteamRoots)) {
        if (-not (Test-Path -LiteralPath $root -PathType Container)) { continue }
        foreach ($library in @(Get-LibraryPaths $root)) {
            $game = Join-Path $library 'steamapps\common\Brotato'
            if (Test-Path -LiteralPath (Join-Path $game 'Brotato.pck') -PathType Leaf) { return $game }
        }
    }
    return $null
}

function Get-VerifiedDownload([string]$Url, [string]$Destination, [string]$ExpectedHash) {
    $ExpectedHash = $ExpectedHash.ToLowerInvariant()
    if (Test-Path -LiteralPath $Destination -PathType Leaf) {
        $existing = (Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($existing -eq $ExpectedHash) {
            Write-Host "cached: $Destination"
            return
        }
    }
    $parent = Split-Path -Parent $Destination
    New-Item -ItemType Directory -Force -Path $parent | Out-Null
    $partial = $Destination + '.part'
    Write-Host "downloading: $Url"
    try {
        Invoke-WebRequest -Uri $Url -OutFile $partial -UseBasicParsing
    }
    catch {
        if (Test-Path -LiteralPath $partial) { Remove-Item -LiteralPath $partial -Force -ErrorAction SilentlyContinue }
        throw
    }
    $actual = (Get-FileHash -LiteralPath $partial -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -ne $ExpectedHash) {
        Remove-Item -LiteralPath $partial -Force -ErrorAction SilentlyContinue
        throw "SHA-256 mismatch for $(Split-Path -Leaf $Destination): got $actual, expected $ExpectedHash"
    }
    Move-Item -LiteralPath $partial -Destination $Destination -Force
    Write-Host "verified: $(Split-Path -Leaf $Destination)"
}

function Expand-VerifiedArchive([string]$Archive, [string]$Destination, [string]$MarkerText) {
    $markerPath = Join-Path $Destination '.bootstrap'
    if (Test-Path -LiteralPath $markerPath -PathType Leaf) {
        $markerValue = (Get-Content -LiteralPath $markerPath -Raw -Encoding UTF8).Trim()
        if ($markerValue -eq $MarkerText) {
            Write-Host "already extracted: $Destination"
            return
        }
    }
    New-Item -ItemType Directory -Force -Path $Destination | Out-Null
    Expand-Archive -LiteralPath $Archive -DestinationPath $Destination -Force
    [System.IO.File]::WriteAllText($markerPath, ($MarkerText + "`n"), $Utf8NoBom)
    Write-Host "extracted: $Destination"
}

try {
    if ($Workspace -eq '') { $Workspace = '.' }
    if (-not (Test-Path -LiteralPath $Workspace -PathType Container)) {
        Write-Host "ERROR: workspace root does not exist: $Workspace"
        exit 2
    }
    $workspacePath = (Resolve-Path -LiteralPath $Workspace).Path

    $game = Find-GameDir
    if (-not $game) {
        Write-Host 'ERROR: Brotato install not found; pass -GameDir <...\steamapps\common\Brotato>'
        exit 2
    }
    Write-Host "Brotato install: $game"
    $game = (Resolve-Path -LiteralPath $game).Path

    $toolsDir = Join-Path $workspacePath '.tools'
    $gdreDir = Join-Path $toolsDir 'gdre'
    $godotsteamDir = Join-Path $toolsDir 'godotsteam'
    $downloads = Join-Path $toolsDir '_downloads'
    New-Item -ItemType Directory -Force -Path $downloads | Out-Null
    New-Item -ItemType Directory -Force -Path $gdreDir | Out-Null
    New-Item -ItemType Directory -Force -Path $godotsteamDir | Out-Null

    Get-VerifiedDownload $GdreUrl (Join-Path $downloads $GdreZip) $GdreHash
    Expand-VerifiedArchive (Join-Path $downloads $GdreZip) $gdreDir "GDRE $GdreVersion $GdreZip"

    Get-VerifiedDownload $GodotSteamUrl (Join-Path $downloads $GodotSteamZip) $GodotSteamHash
    Expand-VerifiedArchive (Join-Path $downloads $GodotSteamZip) $godotsteamDir "GodotSteam $GodotSteamVersion $GodotSteamZip"

    $editor = Get-ChildItem -LiteralPath $godotsteamDir -Recurse -File -Filter 'godotsteam*editor*.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($editor) { Write-Host "GodotSteam editor: $($editor.FullName)" }
    else { Write-Host "GodotSteam editor: not found under $godotsteamDir" }

    $gdreExe = Join-Path $gdreDir 'gdre_tools.exe'
    if (Test-Path -LiteralPath $gdreExe -PathType Leaf) { Write-Host "GDRE executable: $gdreExe" }
    else { Write-Host "GDRE executable: not found under $gdreDir" }

    $projectDir = Join-Path $workspacePath '.game'
    New-Item -ItemType Directory -Force -Path $projectDir | Out-Null
    $sourceData = Join-Path $game 'steam_data.json'
    $targetData = Join-Path $projectDir 'steam_data.json'
    if (-not (Test-Path -LiteralPath $sourceData -PathType Leaf)) {
        Write-Host "ERROR: steam_data.json not found in $game"
        exit 1
    }
    Copy-Item -LiteralPath $sourceData -Destination $targetData -Force
    Write-Host "copied: $sourceData -> $targetData"
    $appIdFile = Join-Path $projectDir 'steam_appid.txt'
    [System.IO.File]::WriteAllText($appIdFile, ($AppId + "`n"), $Utf8NoBom)
    Write-Host "created: $appIdFile (keeps editor runs from restarting the Steam game)"

    if (Test-Path -LiteralPath $gdreExe -PathType Leaf) {
        Write-Host 'next recovery command:'
        Write-Host ('  "{0}" --headless --recover="{1}" --output="{2}"' -f $gdreExe, (Join-Path $game 'Brotato.pck'), $projectDir)
    }
    exit 0
}
catch {
    $message = $_.Exception.Message
    Write-Host "ERROR: $message"
    if ($message -like 'SHA-256*') { exit 1 }
    exit 2
}
