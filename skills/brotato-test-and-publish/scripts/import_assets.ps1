# Open the recovered project in the editor and wait for CSV translation import.
#
# Godot 3.6 does not finish the first filesystem scan with --editor --quit; this
# helper opens the editor, polls the .csv.import sidecars until all dest_files
# .translation resources exist, then closes the editor (unless -KeepOpen).
#
# Usage:
#   import_assets.ps1 [workspace] [-Project DIR] [-Godot PATH] [-Timeout SECONDS]
#                     [-NoWindow] [-KeepOpen]
#
# Exit codes: 0 success, 1 import failed/timeout, 2 usage/IO error.
# Windows PowerShell 5.1 compatible.

[CmdletBinding()]
param(
    [Parameter(Position = 0)][string]$Workspace = '.',
    [string]$Project = '',
    [string]$Godot = '',
    [int]$Timeout = 120,
    [switch]$NoWindow,
    [switch]$KeepOpen
)

$ErrorActionPreference = 'Continue'

if (-not (Test-Path -LiteralPath $Workspace -PathType Container)) {
    Write-Host "ERROR: workspace root does not exist: $Workspace"
    exit 2
}
$workspacePath = (Resolve-Path -LiteralPath $Workspace).Path

if ($Project -eq '') {
    $candidate = Join-Path $workspacePath '.game'
    if (Test-Path -LiteralPath (Join-Path $candidate 'project.godot') -PathType Leaf) {
        $Project = $candidate
    }
    elseif (Test-Path -LiteralPath (Join-Path $workspacePath 'project.godot') -PathType Leaf) {
        $Project = $workspacePath
    }
}
if ($Project -eq '' -or -not (Test-Path -LiteralPath (Join-Path $Project 'project.godot') -PathType Leaf)) {
    Write-Host 'ERROR: recovered project not found (need project.godot)'
    exit 2
}
$projectPath = (Resolve-Path -LiteralPath $Project).Path

if ($Godot -eq '') {
    $tools = Join-Path $workspacePath '.tools\godotsteam'
    if (Test-Path -LiteralPath $tools -PathType Container) {
        $candidate = Get-ChildItem -LiteralPath $tools -Recurse -File -Filter '*editor*.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($candidate) { $Godot = $candidate.FullName }
    }
}
if ($Godot -eq '' -or -not (Test-Path -LiteralPath $Godot -PathType Leaf)) {
    Write-Host 'ERROR: GodotSteam editor not found; run the setup bootstrap or pass -Godot'
    exit 2
}
$godotPath = (Resolve-Path -LiteralPath $Godot).Path

$appIdFile = Join-Path $projectPath 'steam_appid.txt'
$appIdOk = $false
if (Test-Path -LiteralPath $appIdFile -PathType Leaf) {
    try { $appIdOk = ((Get-Content -LiteralPath $appIdFile -Raw -Encoding UTF8).Trim() -eq '1942280') } catch { }
}
if (-not $appIdOk) {
    [System.IO.File]::WriteAllText($appIdFile, "1942280`n", (New-Object System.Text.UTF8Encoding($false)))
}

$csvs = @()
$seen = @{}
$roots = @($projectPath, (Join-Path $workspacePath 'mods-unpacked'))
foreach ($root in $roots) {
    if (-not (Test-Path -LiteralPath $root -PathType Container)) { continue }
    foreach ($csv in @(Get-ChildItem -LiteralPath $root -Recurse -File -Filter '*.csv' -ErrorAction SilentlyContinue)) {
        $key = $csv.FullName.ToLowerInvariant()
        if (-not $seen.ContainsKey($key)) {
            $seen[$key] = $true
            $csvs += $csv
        }
    }
}
if ($csvs.Count -eq 0) {
    Write-Host 'No CSV files found under the project or mods-unpacked; nothing to import.'
    exit 0
}

Write-Host "project: $projectPath"
Write-Host "godot: $godotPath"
Write-Host "CSV files: $($csvs.Count)"

$argString = '--path "' + $projectPath + '" --editor'
if ($NoWindow) { $argString += ' --no-window' }
try {
    $process = Start-Process -FilePath $godotPath -ArgumentList $argString -WorkingDirectory $projectPath -PassThru -NoNewWindow
}
catch {
    Write-Host "ERROR: cannot start Godot editor: $($_.Exception.Message)"
    exit 2
}

$deadline = (Get-Date).AddSeconds($Timeout)
$refRegex = [regex]'"(res://[^"]+\.translation)"'
$missing = @()
while ($true) {
    $missing = @()
    foreach ($csv in $csvs) {
        $sidecar = $csv.FullName + '.import'
        if (-not (Test-Path -LiteralPath $sidecar -PathType Leaf)) {
            $missing += "$($csv.FullName) (.import sidecar not generated yet)"
            continue
        }
        $text = [System.IO.File]::ReadAllText($sidecar)
        foreach ($match in $refRegex.Matches($text)) {
            $ref = $match.Groups[1].Value
            $relative = $ref.Substring(6)
            $inProject = Join-Path $projectPath $relative
            $inWorkspace = Join-Path $workspacePath $relative
            if (-not ((Test-Path -LiteralPath $inProject -PathType Leaf) -or (Test-Path -LiteralPath $inWorkspace -PathType Leaf))) {
                $missing += "$($csv.FullName) ($ref not generated)"
            }
        }
    }
    if ($missing.Count -eq 0) { break }
    if ($process.HasExited) {
        Write-Host "ERROR: editor exited before translations finished (exit $($process.ExitCode))"
        foreach ($item in $missing) { Write-Host "  missing: $item" }
        exit 1
    }
    if ((Get-Date) -ge $deadline) {
        Write-Host "ERROR: timed out after $Timeout seconds waiting for translation import"
        foreach ($item in $missing) { Write-Host "  missing: $item" }
        if (-not $KeepOpen) {
            try { $process.Kill() } catch { }
        }
        exit 1
    }
    Start-Sleep -Milliseconds 500
}

Start-Sleep -Seconds 1
Write-Host "Translations generated for $($csvs.Count) CSV file(s)."
if ($KeepOpen) {
    Write-Host 'Editor left open.'
    exit 0
}
try { $process.Kill() } catch { }
exit 0
