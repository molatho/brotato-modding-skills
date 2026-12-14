# Launch the recovered Brotato project in an isolated test profile.
#
# Usage:
#   launch_test.ps1 [workspace] [-Project DIR] [-Godot PATH] [-NoWindow]
#                   [-Smoke] [-SmokeOut FILE] [-Timeout SECONDS]
#
# Isolation: the child process gets APPDATA=<workspace>/.tools/test-user, so
# user:// (saves, settings, logs, mod configs) is not the real profile. Settings
# for known Steam user ids are pre-created with fullscreen=false.
#
# Smoke mode: sets BROTATO_SMOKE_TEST=1 and BROTATO_SMOKE_TEST_OUT=<file>; the
# mod's smoke helper writes a JSON result and quits.
#
# Exit codes: 0 success, 1 validation/test failure, 2 usage/IO error.
# Windows PowerShell 5.1 compatible. On Linux/macOS use launch_test.py or .sh.

[CmdletBinding()]
param(
    [Parameter(Position = 0)][string]$Workspace = '.',
    [string]$Project = '',
    [string]$Godot = '',
    [switch]$NoWindow,
    [switch]$Smoke,
    [string]$SmokeOut = '',
    [int]$Timeout = 0
)

$ErrorActionPreference = 'Stop'
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$SettingsJson = '{"current_profile_id":0,"settings":{"fullscreen":false}}'

if ($env:OS -ne 'Windows_NT') {
    Write-Host 'ERROR: launch_test.ps1 targets Windows; use launch_test.py or launch_test.sh on this host'
    exit 2
}

if (-not (Test-Path -LiteralPath $Workspace -PathType Container)) {
    Write-Host "ERROR: workspace root does not exist: $Workspace"
    exit 2
}
$workspacePath = (Resolve-Path -LiteralPath $Workspace).Path

if ($Project -eq '') { $Project = Join-Path $workspacePath '.game' }
if (-not (Test-Path -LiteralPath (Join-Path $Project 'project.godot') -PathType Leaf)) {
    Write-Host "ERROR: recovered project not found (need project.godot): $Project"
    exit 2
}
$projectPath = (Resolve-Path -LiteralPath $Project).Path
$appIdFile = Join-Path $projectPath 'steam_appid.txt'
$appIdOk = $false
if (Test-Path -LiteralPath $appIdFile -PathType Leaf) {
    try { $appIdOk = ((Get-Content -LiteralPath $appIdFile -Raw -Encoding UTF8).Trim() -eq '1942280') } catch { }
}
if (-not $appIdOk) {
    [System.IO.File]::WriteAllText($appIdFile, "1942280`n", $Utf8NoBom)
    Write-Host "created: $appIdFile"
}

if ($Godot -eq '') {
    $toolsDir = Join-Path $workspacePath '.tools\godotsteam'
    $candidate = $null
    if (Test-Path -LiteralPath $toolsDir -PathType Container) {
        $candidate = Get-ChildItem -LiteralPath $toolsDir -Recurse -File -Filter '*editor*.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
    }
    if ($candidate) { $Godot = $candidate.FullName }
}
if ($Godot -eq '' -or -not (Test-Path -LiteralPath $Godot -PathType Leaf)) {
    Write-Host 'ERROR: GodotSteam editor not found; run the setup bootstrap or pass -Godot'
    exit 2
}
$godotPath = (Resolve-Path -LiteralPath $Godot).Path

$testUser = Join-Path $workspacePath '.tools\test-user'
New-Item -ItemType Directory -Force -Path $testUser | Out-Null

$profileIds = New-Object System.Collections.Generic.List[string]
$realUserRoot = Join-Path $env:APPDATA 'Brotato'
if (Test-Path -LiteralPath $realUserRoot -PathType Container) {
    foreach ($dir in @(Get-ChildItem -LiteralPath $realUserRoot -Directory -ErrorAction SilentlyContinue)) {
        if ($dir.Name -match '^\d{17}$' -or $dir.Name -eq 'user') {
            if (-not $profileIds.Contains($dir.Name)) { $profileIds.Add($dir.Name) }
        }
    }
}
$steamRoots = @()
try {
    $props = Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction Stop
    if ($props.SteamPath) { $steamRoots += $props.SteamPath }
}
catch { }
$steamRoots += 'C:\Program Files (x86)\Steam'
$steamRoots += 'C:\Program Files\Steam'
foreach ($root in $steamRoots) {
    $loginUsers = Join-Path $root 'config\loginusers.vdf'
    if (-not (Test-Path -LiteralPath $loginUsers -PathType Leaf)) { continue }
    $text = Get-Content -LiteralPath $loginUsers -Raw -Encoding UTF8
    foreach ($match in [regex]::Matches($text, '"(7656119\d{10})"')) {
        if (-not $profileIds.Contains($match.Groups[1].Value)) { $profileIds.Add($match.Groups[1].Value) }
    }
}
if (-not $profileIds.Contains('user')) { $profileIds.Add('user') }

$profiles = @()
foreach ($profileId in $profileIds) {
    $directory = Join-Path (Join-Path $testUser 'Brotato') $profileId
    New-Item -ItemType Directory -Force -Path $directory | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $directory 'settings.json'), ($SettingsJson + "`n"), $Utf8NoBom)
    $profiles += $profileId
}

$resultPath = $null
$envSmoke = $env:BROTATO_SMOKE_TEST
$envSmokeOut = $env:BROTATO_SMOKE_TEST_OUT
if ($Smoke) {
    if ($SmokeOut -eq '') {
        $resultPath = Join-Path $workspacePath '.tools\test-results\smoke_test.json'
    }
    else {
        $resultPath = $SmokeOut
        if (-not [System.IO.Path]::IsPathRooted($resultPath)) {
            $resultPath = Join-Path $workspacePath $resultPath
        }
    }
    $resultPath = [System.IO.Path]::GetFullPath($resultPath)
    $resultParent = Split-Path -Parent $resultPath
    New-Item -ItemType Directory -Force -Path $resultParent | Out-Null
    if (Test-Path -LiteralPath $resultPath -PathType Leaf) {
        Remove-Item -LiteralPath $resultPath -Force
    }
    if ($Timeout -eq 0) { $Timeout = 60 }
}

Write-Host "project: $projectPath"
Write-Host "godot: $godotPath"
Write-Host "isolated user dir: $testUser"
Write-Host "profiles: $($profiles -join ', ')"
if ($Smoke) { Write-Host "smoke result: $resultPath" }
Write-Host "logs: $testUser\Brotato\<steamid>\logs\"

$argString = '--path "' + $projectPath + '"'
if ($NoWindow) { $argString += ' --no-window' }

$oldAppData = $env:APPDATA
$process = $null
try {
    $env:APPDATA = $testUser
    if ($Smoke) {
        $env:BROTATO_SMOKE_TEST = '1'
        $env:BROTATO_SMOKE_TEST_OUT = $resultPath
    }
    $process = Start-Process -FilePath $godotPath -ArgumentList $argString -WorkingDirectory $projectPath -PassThru -NoNewWindow
}
catch {
    Write-Host "ERROR: cannot start Godot: $($_.Exception.Message)"
    exit 2
}
finally {
    $env:APPDATA = $oldAppData
    $env:BROTATO_SMOKE_TEST = $envSmoke
    $env:BROTATO_SMOKE_TEST_OUT = $envSmokeOut
}

$timedOut = $false
if ($Timeout -gt 0) {
    if (-not $process.WaitForExit($Timeout * 1000)) {
        $timedOut = $true
        try { $process.Kill() } catch { }
        try { $process.WaitForExit() } catch { }
        Write-Host "timeout: terminated the game after $Timeout seconds"
    }
}
else {
    $process.WaitForExit()
}
try { $process.Refresh() } catch { }

if ($Smoke) {
    if (-not (Test-Path -LiteralPath $resultPath -PathType Leaf)) {
        Write-Host "SMOKE FAIL: no result file written (timedOut=$timedOut, exit=$($process.ExitCode))"
        exit 1
    }
    try {
        $result = Get-Content -LiteralPath $resultPath -Raw -Encoding UTF8 | ConvertFrom-Json
    }
    catch {
        Write-Host "SMOKE FAIL: cannot read result: $($_.Exception.Message)"
        exit 1
    }
    $json = $result | ConvertTo-Json -Depth 10
    Write-Host "SMOKE: $json"
    if ($result.ok -eq $true) { exit 0 }
    exit 1
}

if ($timedOut) { exit 0 }
if ($null -ne $process.ExitCode) { exit $process.ExitCode }
exit 2
