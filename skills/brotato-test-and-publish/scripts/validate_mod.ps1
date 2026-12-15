# Validate a mod beyond its manifest (game 1.2.0.6).
#
# Checks:
#   * every literal res:// reference in .gd/.tscn/.tres/.import/.gdshader resolves
#   * every imported asset and CSV has its .import sidecar
#   * every res://.import/<cache> reference exists in project .import or workspace .import
#
# This does NOT repeat the manifest rules; run validate_manifest first.
#
# Usage:
#   validate_mod.ps1 <mod-folder> [-Project <recovered project>]
#   validate_mod.ps1 -All [workspace-root] [-Project <recovered project>]
#
# Exit code 0 = no errors, 1 = at least one error, 2 = usage/IO error.
# Windows PowerShell 5.1 compatible.

[CmdletBinding()]
param(
    [Parameter(Position = 0)][string]$ModFolder = '',
    [string]$Project = '',
    [switch]$All
)

$ErrorActionPreference = 'Continue'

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
    Write-Host "Validating all own mods under $modsRoot"
    $sawValidation = $false
    $sawUsage = $false
    foreach ($modDir in $modDirs) {
        & $PSCommandPath $modDir.FullName -Project $Project
        if ($LASTEXITCODE -eq 1) { $sawValidation = $true }
        elseif ($LASTEXITCODE -ne 0) { $sawUsage = $true }
    }
    if ($sawValidation) { exit 1 }
    if ($sawUsage) { exit 2 }
    exit 0
}

if ($ModFolder -eq '') {
    Write-Host 'Usage: validate_mod.ps1 <mod-folder> [-Project <recovered project>]'
    Write-Host '       validate_mod.ps1 -All [workspace-root] [-Project <recovered project>]'
    exit 2
}

function Resolve-Target([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    return (Resolve-Path -LiteralPath $Path).Path
}

$targetPath = Resolve-Target $ModFolder
if ($null -eq $targetPath) {
    Write-Host "ERROR: does not exist: $ModFolder"
    exit 2
}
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
        $overridePath = Resolve-Target $Override
        if ($null -ne $overridePath -and (Test-Path -LiteralPath (Join-Path $overridePath 'project.godot') -PathType Leaf)) {
            return $overridePath
        }
        return $null
    }
    $modsRoot = Split-Path -Parent $ModDir
    $candidates = @()
    if ((Split-Path -Leaf $modsRoot) -eq 'mods-unpacked') {
        $base = Split-Path -Parent $modsRoot
        $candidates += (Join-Path $base '.game')
        $candidates += $base
    }
    else {
        $candidates += (Split-Path -Parent $ModDir)
        $candidates += (Split-Path -Parent (Split-Path -Parent $ModDir))
    }
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath (Join-Path $candidate 'project.godot') -PathType Leaf) {
            return (Resolve-Path -LiteralPath $candidate).Path
        }
    }
    return $null
}

$projectPath = Find-ProjectDir $modDir $Project
if ($Project -ne '' -and $null -eq $projectPath) {
    Write-Host "ERROR: -Project does not contain project.godot: $Project"
    exit 2
}
$modsRoot = Split-Path -Parent $modDir
$workspace = $null
$staging = $null
if ((Split-Path -Leaf $modsRoot) -eq 'mods-unpacked') {
    $workspace = Split-Path -Parent $modsRoot
    $staging = Join-Path $workspace '.import'
}

Write-Host "Validating (mod checks) $(Split-Path -Leaf $modDir)"
if ($null -eq $projectPath) {
    Write-Host '  WARN  recovered project not found; game/dependency res:// refs and import caches were not checked'
}
else {
    Write-Host "  project: $projectPath"
}

function Resolve-Ref([string]$Ref, [string]$ModDir, [string]$ProjectPath, [string]$StagingPath) {
    $path = $Ref.Substring(6)
    if ($path -match '[%{}*]') { return @{ Exists = $true; Checked = $false } }
    $path = $path.TrimEnd('.', ',', ':')
    $modsRoot = Split-Path -Parent $ModDir
    if ($path.StartsWith('mods-unpacked/')) {
        $rest = $path.Substring('mods-unpacked/'.Length)
        if ((Split-Path -Leaf $modsRoot) -eq 'mods-unpacked') {
            return @{ Exists = (Test-Path -LiteralPath (Join-Path $modsRoot $rest)); Checked = $true }
        }
        if ($null -ne $ProjectPath) {
            return @{ Exists = (Test-Path -LiteralPath (Join-Path (Join-Path $ProjectPath 'mods-unpacked') $rest)); Checked = $true }
        }
        return @{ Exists = $true; Checked = $false }
    }
    if ($path.StartsWith('.import/')) {
        $name = $path.Substring('.import/'.Length)
        $exists = $false
        if ($null -ne $ProjectPath -and (Test-Path -LiteralPath (Join-Path (Join-Path $ProjectPath '.import') $name) -PathType Leaf)) { $exists = $true }
        if (-not $exists -and $null -ne $StagingPath -and (Test-Path -LiteralPath (Join-Path $StagingPath $name) -PathType Leaf)) { $exists = $true }
        if (-not $exists -and $null -eq $ProjectPath -and $null -eq $StagingPath) { return @{ Exists = $true; Checked = $false } }
        return @{ Exists = $exists; Checked = $true }
    }
    if ($null -eq $ProjectPath) { return @{ Exists = $true; Checked = $false } }
    return @{ Exists = (Test-Path -LiteralPath (Join-Path $ProjectPath $path)); Checked = $true }
}

$scanExtensions = @('.gd', '.tscn', '.tres', '.import', '.gdshader')
$importExtensions = @('.png', '.jpg', '.jpeg', '.webp', '.svg', '.ogg', '.wav', '.mp3', '.ttf', '.otf', '.glb', '.gltf', '.obj', '.dae', '.csv')
$refRegex = [regex]"res://[^\s`"'<>\),;]+"
$errors = New-Object System.Collections.Generic.List[string]
$warnings = New-Object System.Collections.Generic.List[string]
$missing = [ordered]@{}
$checkedRefs = 0

foreach ($file in @(Get-ChildItem -LiteralPath $modDir -Recurse -File -ErrorAction SilentlyContinue)) {
    $ext = $file.Extension.ToLowerInvariant()
    if ($scanExtensions -notcontains $ext) { continue }
    try {
        $text = [System.IO.File]::ReadAllText($file.FullName)
    }
    catch {
        $warnings.Add("cannot read $($file.FullName.Substring($modDir.Length + 1)): $($_.Exception.Message)")
        continue
    }
    if ($ext -eq '.gd') {
        $lines = $text -split "`n"
        $clean = @()
        foreach ($line in $lines) {
            $clean += (($line -split '#', 2)[0])
        }
        $text = $clean -join "`n"
    }
    $relative = $file.FullName.Substring($modDir.Length + 1)
    foreach ($match in $refRegex.Matches($text)) {
        $ref = $match.Value
        $result = Resolve-Ref $ref $modDir $projectPath $staging
        if (-not $result.Checked) { continue }
        $checkedRefs++
        if (-not $result.Exists) {
            if (-not $missing.Contains($ref)) { $missing[$ref] = $relative }
        }
    }
}
foreach ($ref in $missing.Keys) {
    $errors.Add("missing res:// target: $ref (referenced in $($missing[$ref]))")
}

foreach ($file in @(Get-ChildItem -LiteralPath $modDir -Recurse -File -ErrorAction SilentlyContinue)) {
    $ext = $file.Extension.ToLowerInvariant()
    if ($importExtensions -notcontains $ext) { continue }
    $sidecar = $file.FullName + '.import'
    if (-not (Test-Path -LiteralPath $sidecar -PathType Leaf)) {
        $relative = $file.FullName.Substring($modDir.Length + 1)
        if ($ext -eq '.csv') {
            $errors.Add("translation CSV has not been imported (missing $($file.Name).import): $relative")
        }
        else {
            $errors.Add("asset has not been imported (missing $($file.Name).import): $relative")
        }
    }
}

Write-Host "  res:// references checked: $checkedRefs"
foreach ($warning in $warnings) { Write-Host "  WARN  $warning" }
foreach ($error in $errors) { Write-Host "  ERROR $error" }
if ($errors.Count -gt 0) {
    Write-Host "`nFAIL - $($errors.Count) error(s), $($warnings.Count) warning(s)"
    exit 1
}
Write-Host "`nPASS - mod checks clean ($($warnings.Count) warning(s))"
exit 0
