# Build a Brotato mod zip from a mod folder and its compiled import cache.
#
# Usage:
#   build_mod.ps1 <mod-folder> [-Project <recovered project>] [-Out <dist folder>]
#   build_mod.ps1 -All [workspace-root] [-Project <recovered project>] [-Out <dist folder>]
#
# Zip root: mods-unpacked/<namespace>-<name>/... and .import/<cache files>.
# The builder re-opens the zip and verifies the layout and referenced import files.
#
# Exit code 0 = built and verified, 1 = validation failure, 2 = usage/IO error.
# Windows PowerShell 5.1 compatible.

[CmdletBinding()]
param(
    [Parameter(Position = 0)][string]$ModFolder = '',
    [string]$Project = '',
    [string]$Out = '',
    [switch]$All
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Test-IsLinkPath([string]$Path) {
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if ($null -eq $item) { return $false }
    return [bool]($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint)
}

if ($All) {
    $rootArg = if ($ModFolder -ne '') { $ModFolder } else { (Get-Location).Path }
    if (-not (Test-Path -LiteralPath $rootArg -PathType Container)) {
        Write-Host "ERROR: workspace root does not exist: $rootArg"
        exit 2
    }
    $rootPath = (Resolve-Path -LiteralPath $rootArg).Path
    $modsRoot = if ((Split-Path -Leaf $rootPath) -eq 'mods-unpacked') { $rootPath } else { Join-Path $rootPath 'mods-unpacked' }
    if (-not (Test-Path -LiteralPath $modsRoot -PathType Container)) {
        Write-Host "ERROR: mods-unpacked/ not found under: $rootArg"
        exit 2
    }
    $modDirs = @(Get-ChildItem -LiteralPath $modsRoot -Directory -Force -ErrorAction SilentlyContinue |
        Where-Object {
            -not $_.Name.StartsWith('.') -and
            -not (Test-IsLinkPath $_.FullName) -and
            (Test-Path -LiteralPath (Join-Path $_.FullName 'manifest.json') -PathType Leaf)
        } | Sort-Object Name)
    if ($modDirs.Count -eq 0) {
        Write-Host "ERROR: no own mods found under $modsRoot"
        exit 1
    }
    Write-Host "Building all own mods under $modsRoot"
    $sawValidation = $false
    $sawUsage = $false
    foreach ($modDir in $modDirs) {
        & $PSCommandPath $modDir.FullName -Project $Project -Out $Out
        if ($LASTEXITCODE -eq 1) { $sawValidation = $true }
        elseif ($LASTEXITCODE -ne 0) { $sawUsage = $true }
    }
    if ($sawValidation) { exit 1 }
    if ($sawUsage) { exit 2 }
    exit 0
}

if ($ModFolder -eq '') {
    Write-Host 'Usage: build_mod.ps1 <mod-folder> [-Project <recovered project>] [-Out <dist folder>]'
    Write-Host '       build_mod.ps1 -All [workspace-root] [-Project <recovered project>] [-Out <dist folder>]'
    exit 2
}
if (-not (Test-Path -LiteralPath $ModFolder)) {
    Write-Host "ERROR: does not exist: $ModFolder"
    exit 2
}
$targetPath = (Resolve-Path -LiteralPath $ModFolder).Path
if ((Test-Path -LiteralPath $targetPath -PathType Leaf) -and (Split-Path -Leaf $targetPath) -eq 'manifest.json') {
    $modDir = Split-Path -Parent $targetPath
}
else {
    $modDir = $targetPath
    if (-not (Test-Path -LiteralPath $modDir -PathType Container)) {
        Write-Host "ERROR: not a directory: $ModFolder"
        exit 2
    }
}

function Find-ProjectDir([string]$ModDir, [string]$Override) {
    if ($Override -ne '') {
        if (-not (Test-Path -LiteralPath $Override)) { return $null }
        $overridePath = (Resolve-Path -LiteralPath $Override).Path
        if (Test-Path -LiteralPath (Join-Path $overridePath 'project.godot') -PathType Leaf) { return $overridePath }
        return $null
    }
    $modsRoot = Split-Path -Parent $ModDir
    if ((Split-Path -Leaf $modsRoot) -eq 'mods-unpacked') {
        $base = Split-Path -Parent $modsRoot
        $candidates = @((Join-Path $base '.game'), $base)
    }
    else {
        $candidates = @((Split-Path -Parent $ModDir), (Split-Path -Parent (Split-Path -Parent $ModDir)))
    }
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath (Join-Path $candidate 'project.godot') -PathType Leaf) {
            return (Resolve-Path -LiteralPath $candidate).Path
        }
    }
    return $null
}

$manifestPath = Join-Path $modDir 'manifest.json'
if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
    Write-Host "ERROR: manifest.json not found in $modDir"
    exit 1
}
try {
    $manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
}
catch {
    Write-Host "ERROR: cannot read manifest.json: $($_.Exception.Message)"
    exit 1
}
if (-not $manifest.namespace -or -not $manifest.name) {
    Write-Host 'ERROR: manifest namespace/name are required'
    exit 1
}
$modId = "$($manifest.namespace)-$($manifest.name)"
if ((Split-Path -Leaf $modDir) -ne $modId) {
    Write-Host "ERROR: mod folder name ($((Split-Path -Leaf $modDir))) must equal manifest id ($modId); run validate_manifest"
    exit 1
}

$projectPath = Find-ProjectDir $modDir $Project
if ($Project -ne '' -and $null -eq $projectPath) {
    Write-Host 'ERROR: -Project does not contain project.godot'
    exit 2
}
$modsRoot = Split-Path -Parent $modDir
$workspace = $null
$staging = $null
if ((Split-Path -Leaf $modsRoot) -eq 'mods-unpacked') {
    $workspace = Split-Path -Parent $modsRoot
    $staging = Join-Path $workspace '.import'
}
if ($Out -ne '') {
    $outDir = $Out
    if (-not [System.IO.Path]::IsPathRooted($outDir)) { $outDir = Join-Path (Get-Location).Path $outDir }
    $outDir = [System.IO.Path]::GetFullPath($outDir)
}
else {
    $base = if ($null -ne $workspace) { $workspace } else { Split-Path -Parent $modDir }
    $outDir = Join-Path $base 'dist'
}
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$outZip = Join-Path $outDir ($modId + '.zip')

$needed = [ordered]@{}
$importRegex = [regex]'res://\.import/([^"\s]+)'
foreach ($sidecar in @(Get-ChildItem -LiteralPath $modDir -Recurse -File -Filter '*.import' -ErrorAction SilentlyContinue)) {
    $text = [System.IO.File]::ReadAllText($sidecar.FullName)
    foreach ($match in $importRegex.Matches($text)) {
        $name = Split-Path -Leaf $match.Groups[1].Value
        if (-not $name) { continue }
        $projectCache = if ($null -ne $projectPath) { Join-Path (Join-Path $projectPath '.import') $name } else { $null }
        $stagingCache = if ($null -ne $staging) { Join-Path $staging $name } else { $null }
        if ($null -ne $projectCache -and (Test-Path -LiteralPath $projectCache -PathType Leaf)) {
            $needed[$name] = $projectCache
        }
        elseif ($null -ne $stagingCache -and (Test-Path -LiteralPath $stagingCache -PathType Leaf)) {
            $needed[$name] = $stagingCache
        }
        else {
            Write-Host "ERROR: import cache file missing for $($sidecar.FullName.Substring($modDir.Length + 1)): $name"
            exit 1
        }
    }
}

$temp = Join-Path ([System.IO.Path]::GetTempPath()) ("brotato-build-" + [guid]::NewGuid().ToString('N'))
try {
    $modDest = Join-Path (Join-Path $temp 'mods-unpacked') $modId
    New-Item -ItemType Directory -Force -Path $modDest | Out-Null
    Copy-Item -Path (Join-Path $modDir '*') -Destination $modDest -Recurse -Force
    Get-ChildItem -LiteralPath $modDest -Recurse -File -Filter '.brotato-*' -ErrorAction SilentlyContinue | Remove-Item -Force
    $importDest = Join-Path $temp '.import'
    if ($needed.Count -gt 0) {
        New-Item -ItemType Directory -Force -Path $importDest | Out-Null
        foreach ($name in $needed.Keys) {
            Copy-Item -LiteralPath $needed[$name] -Destination (Join-Path $importDest $name) -Force
        }
    }
    if (Test-Path -LiteralPath $outZip -PathType Leaf) { Remove-Item -LiteralPath $outZip -Force }
    $zipWriter = [System.IO.Compression.ZipFile]::Open($outZip, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($file in @(Get-ChildItem -LiteralPath $temp -Recurse -File)) {
            $relative = $file.FullName.Substring($temp.Length + 1).Replace('\', '/')
            $entry = $zipWriter.CreateEntry($relative, [System.IO.Compression.CompressionLevel]::Optimal)
            $input = [System.IO.File]::OpenRead($file.FullName)
            $output = $entry.Open()
            try { $input.CopyTo($output) }
            finally { $output.Dispose(); $input.Dispose() }
        }
    }
    finally {
        $zipWriter.Dispose()
    }
}
catch {
    Write-Host "ERROR: writing zip failed: $($_.Exception.Message)"
    exit 2
}
finally {
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue }
}

$errors = New-Object System.Collections.Generic.List[string]
$zip = [System.IO.Compression.ZipFile]::OpenRead($outZip)
try {
    $names = @($zip.Entries | ForEach-Object { $_.FullName })
    if ($names -notcontains "mods-unpacked/$modId/manifest.json") { $errors.Add("zip is missing mods-unpacked/$modId/manifest.json") }
    if ($names -notcontains "mods-unpacked/$modId/mod_main.gd") { $errors.Add("zip is missing mods-unpacked/$modId/mod_main.gd") }
    foreach ($name in $needed.Keys) {
        if ($names -notcontains ".import/$name") { $errors.Add("zip is missing import cache .import/$name") }
    }
    foreach ($entry in $names) {
        if (-not ($entry.StartsWith('.import/') -or $entry.StartsWith("mods-unpacked/$modId/"))) {
            $errors.Add("unexpected zip root entry: $entry")
        }
    }
}
finally {
    $zip.Dispose()
}

if ($errors.Count -gt 0) {
    Write-Host "ERROR: built zip failed layout verification: $outZip"
    foreach ($error in $errors) { Write-Host "  ERROR $error" }
    exit 1
}

$modFileCount = @(Get-ChildItem -LiteralPath $modDir -Recurse -File | Where-Object { $_.Name -notlike '.brotato-*' }).Count
Write-Host "Built: $outZip"
Write-Host "  mod files: $modFileCount"
Write-Host "  import cache files: $($needed.Count)"
Write-Host "  root entries: mods-unpacked/$modId/ and .import/ (verified)"
exit 0
