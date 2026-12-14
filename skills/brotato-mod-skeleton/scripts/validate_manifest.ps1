# validate_manifest.ps1 - PowerShell validator for Brotato mod manifests.
# Equivalent to validate_manifest.py and validate_manifest.sh.
# Uses only built-in PowerShell (Windows PowerShell 5.1+ / PowerShell 7).
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File validate_manifest.ps1 <mod-folder | manifest.json>
#   pwsh -File validate_manifest.ps1 <mod-folder | manifest.json>
#
# Exit code 0 = valid (warnings allowed), 1 = errors, 2 = usage/IO problem.

param(
    [Parameter(Position = 0)]
    [string]$Path
)

$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($Path)) {
    Write-Host 'Usage: validate_manifest.ps1 <mod-folder | path/to/manifest.json>'
    exit 2
}

$errors = @()
$warnings = @()

function Add-Err([string]$Message) { $script:errors += $Message }
function Add-Warn([string]$Message) { $script:warnings += $Message }

if (Test-Path -LiteralPath $Path -PathType Leaf) {
    $manifestPath = (Resolve-Path -LiteralPath $Path).Path
    $modDir = Split-Path -Parent $manifestPath
}
elseif (Test-Path -LiteralPath $Path -PathType Container) {
    $modDir = (Resolve-Path -LiteralPath $Path).Path
    $manifestPath = Join-Path $modDir 'manifest.json'
}
else {
    Write-Host "ERROR: not a file or directory: $Path"
    exit 2
}

if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
    Write-Host "ERROR: missing manifest.json at $manifestPath"
    exit 1
}

try {
    $raw = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8
    $manifest = $raw | ConvertFrom-Json
}
catch {
    Write-Host "ERROR: manifest.json is not valid JSON: $($_.Exception.Message)"
    exit 1
}

if ($manifest -isnot [System.Management.Automation.PSCustomObject]) {
    Write-Host 'ERROR: manifest.json must contain a JSON object'
    exit 1
}

$NamePattern = '^[a-zA-Z0-9_]{3,}$'
$SemverPattern = '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'

function Has-Prop($Object, [string]$Name) {
    if ($null -eq $Object) { return $false }
    return ($Object.PSObject.Properties.Name -contains $Name)
}

function Get-Prop($Object, [string]$Name) {
    if (-not (Has-Prop $Object $Name)) { return $null }
    # The unary comma stops PowerShell from unrolling an array on return.
    return ,$Object.PSObject.Properties[$Name].Value
}

function Get-ArrayProp($Object, [string]$Name) {
    $value = Get-Prop $Object $Name
    if ($null -eq $value) { return ,@() }
    if ($value -is [System.Array]) { return ,$value }
    return ,@($value)
}

function Get-IdProblem($Id) {
    if ($Id -isnot [string]) { return 'mod id is not a string' }
    $dashCount = $Id.Length - $Id.Replace('-', '').Length
    if ($dashCount -ne 1) { return "expected exactly one hyphen, got $dashCount" }
    if ($Id.Length -lt 7) { return "too short ($($Id.Length) chars, need >= 7)" }
    $parts = $Id -split '-', 2
    if ($parts[0] -notmatch $NamePattern) { return "invalid namespace $($parts[0])" }
    if ($parts[1] -notmatch $NamePattern) { return "invalid name $($parts[1])" }
    return $null
}

# --- required root keys -----------------------------------------------------
foreach ($key in @('name', 'namespace', 'version_number', 'website_url', 'description', 'dependencies', 'extra')) {
    if (-not (Has-Prop $manifest $key)) { Add-Err "missing required root key: $key" }
}

# --- name / namespace / version --------------------------------------------
$name = Get-Prop $manifest 'name'
$namespace = Get-Prop $manifest 'namespace'
foreach ($pair in @(@('name', $name), @('namespace', $namespace))) {
    $field = $pair[0]
    $value = $pair[1]
    if ($value -isnot [string] -or $value -notmatch $NamePattern) {
        Add-Err "$field must be a string matching the name pattern (letters, digits, underscore; >= 3 chars); got '$value'"
    }
}

$version = Get-Prop $manifest 'version_number'
if ($version -isnot [string] -or $version -notmatch $SemverPattern) {
    Add-Err "version_number must be strict semver x.y.z; got '$version'"
}
elseif ($version.Length -gt 16) {
    Add-Err "version_number must be <= 16 chars; got $($version.Length)"
}

# --- extra.godot ------------------------------------------------------------
$extra = Get-Prop $manifest 'extra'
$godot = Get-Prop $extra 'godot'
if ($godot -isnot [System.Management.Automation.PSCustomObject]) {
    Add-Err 'missing extra.godot object'
    $godot = $null
}
else {
    foreach ($key in @('authors', 'compatible_mod_loader_version', 'compatible_game_version')) {
        if (-not (Has-Prop $godot $key)) { Add-Err "missing required extra.godot key: $key" }
    }
}

if ($null -ne $godot) {
    $mlVersions = Get-Prop $godot 'compatible_mod_loader_version'
    if ($mlVersions -is [string]) {
        Add-Warn 'compatible_mod_loader_version is a single string; the array form is required in ModLoader 6.x'
    }
    elseif ($null -ne $mlVersions) {
        if ($mlVersions -isnot [System.Array]) {
            Add-Err 'compatible_mod_loader_version must be an array of semver strings'
        }
        else {
            foreach ($v in @($mlVersions)) {
                if ($v -isnot [string] -or $v -notmatch $SemverPattern) {
                    Add-Err "compatible_mod_loader_version entry is not semver: '$v'"
                }
            }
        }
    }

    $schema = Get-Prop $godot 'config_schema'
    if ($null -ne $schema -and ($schema -is [System.Array] -or $schema -is [string])) {
        Add-Err 'extra.godot.config_schema must be an object'
    }
}

# --- mod id and directory name ---------------------------------------------
$modId = $null
if ($name -is [string] -and $namespace -is [string] -and $name -ne '' -and $namespace -ne '') {
    $modId = "$namespace-$name"
    $problem = Get-IdProblem $modId
    if ($null -ne $problem) {
        Add-Err "derived mod id '$modId' is invalid: $problem"
    }
    else {
        $dirName = Split-Path -Leaf $modDir
        if ($dirName -ne $modId) {
            Add-Err "mod directory name '$dirName' does not match namespace-name '$modId'"
        }
    }
}

# --- relationship arrays -----------------------------------------------------
$arrayParents = @(
    @('dependencies', $manifest),
    @('optional_dependencies', $godot),
    @('incompatibilities', $godot),
    @('load_before', $godot)
)
foreach ($spec in $arrayParents) {
    if (Has-Prop $spec[1] $spec[0]) {
        $rawValue = Get-Prop $spec[1] $spec[0]
        if ($null -ne $rawValue -and $rawValue -isnot [System.Array]) {
            Add-Err "$($spec[0]) must be an array"
        }
    }
}

$arrays = @{
    'dependencies'          = Get-ArrayProp $manifest 'dependencies'
    'optional_dependencies' = Get-ArrayProp $godot 'optional_dependencies'
    'incompatibilities'     = Get-ArrayProp $godot 'incompatibilities'
    'load_before'           = Get-ArrayProp $godot 'load_before'
}

foreach ($field in @($arrays.Keys)) {
    $arr = $arrays[$field]
    foreach ($mid in @($arr)) {
        $problem = Get-IdProblem $mid
        if ($null -ne $problem) { Add-Err "$field entry '$mid' is invalid: $problem" }
        if ($modId -and $mid -eq $modId) { Add-Err "$field lists the mod's own id ($modId)" }
    }
}

$pairs = @(
    @('dependencies', 'incompatibilities'),
    @('optional_dependencies', 'dependencies'),
    @('optional_dependencies', 'incompatibilities'),
    @('load_before', 'dependencies'),
    @('load_before', 'optional_dependencies'),
    @('load_before', 'incompatibilities')
)
foreach ($pair in $pairs) {
    $a = @($arrays[$pair[0]])
    $b = @($arrays[$pair[1]])
    $dupes = @($a | Where-Object { $b -contains $_ } | Sort-Object -Unique)
    if ($dupes.Count -gt 0) {
        Add-Err "ids present in both $($pair[0]) and $($pair[1]): $($dupes -join ', ')"
    }
}

# --- required files ----------------------------------------------------------
$mainPath = Join-Path $modDir 'mod_main.gd'
if (-not (Test-Path -LiteralPath $mainPath -PathType Leaf)) {
    Add-Err 'missing required file: mod_main.gd (must sit next to manifest.json)'
}
else {
    $mainText = Get-Content -LiteralPath $mainPath -Raw -Encoding UTF8
    if ($mainText -notmatch '(?m)^\s*extends\s+Node\b') {
        Add-Warn 'mod_main.gd does not declare "extends Node"'
    }
}

# --- optional, informative ---------------------------------------------------
if ((Has-Prop $manifest 'website_url') -and [string]::IsNullOrEmpty((Get-Prop $manifest 'website_url'))) {
    Add-Warn 'website_url is empty (allowed, but must be present)'
}
if ((Has-Prop $manifest 'description') -and [string]::IsNullOrWhiteSpace((Get-Prop $manifest 'description'))) {
    Add-Warn 'description is empty'
}

Write-Host "Validating $(Split-Path -Leaf $modDir)  ($manifestPath)"
foreach ($w in $warnings) { Write-Host "  WARN  $w" }
foreach ($e in $errors) { Write-Host "  ERROR $e" }
if ($errors.Count -gt 0) {
    Write-Host ""
    Write-Host "FAIL - $($errors.Count) error(s), $($warnings.Count) warning(s)"
    exit 1
}
Write-Host ""
Write-Host "PASS - manifest and required files look valid ($($warnings.Count) warning(s))"
exit 0
