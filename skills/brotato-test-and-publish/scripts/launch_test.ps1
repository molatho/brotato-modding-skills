# Launch the recovered Brotato project in an isolated test profile.
#
# Usage:
#   launch_test.ps1 [workspace] [-Project DIR] [-Godot PATH] [-NoWindow]
#                   [-Mod MOD-ID] [-AllMods]
#                   [-Smoke] [-SmokeOut FILE]
#                   [-Playtest] [-PlaytestSeconds SECONDS] [-PlaytestOut FILE]
#                   [-Progress] [-ProgressOut FILE] [-FreshProfile]
#                   [-Timeout SECONDS]
#
# Isolation: the child process gets APPDATA=<workspace>/.tools/test-user, so
# user:// (saves, settings, logs, mod configs) is not the real profile. Settings
# for known Steam user ids are pre-created with fullscreen=false and volume 0.1
# on all channels.
#
# Mod selection: -Mod MOD-ID enables only that mod and its required dependency
# closure, loads its .brotato-playtest.json recipe, and sets the helper target
# variables. -AllMods enables every mod instead (still using the target recipe
# when -Mod is supplied). Without -Mod all mods are active.
#
# Smoke mode: sets BROTATO_SMOKE_TEST=1 and BROTATO_SMOKE_TEST_OUT=<file>; the
# mod's smoke helper writes a JSON result and quits.
#
# Playtest mode: sets BROTATO_PLAYTEST=1, BROTATO_PLAYTEST_OUT=<file>, and
# BROTATO_PLAYTEST_SECONDS=<seconds>; the playtest helper starts a real run,
# writes a JSON result, and quits. The current godot.log and modloader.log are
# then scanned for runtime errors (shutdown-only engine noise is ignored).
#
# Progress mode: sets BROTATO_PROGRESS_TEST=1 and BROTATO_PROGRESS_TEST_OUT=<file>;
# the progress helper completes configured win challenges, checks reward unlocks,
# and reports the run-start inventory. -FreshProfile clears the isolated test
# profile before launch (never the real profile). With -Mod, unrelated mods are
# also added to the active ModLoader editor options profile's disabled_mods list
# for the duration of the run, so their manifests/configs are not scanned.
#
# Exit codes: 0 success, 1 validation/test failure, 2 usage/IO error.
# Windows PowerShell 5.1 compatible. On Linux/macOS use launch_test.py or .sh.

[CmdletBinding()]
param(
    [Parameter(Position = 0)][string]$Workspace = '.',
    [string]$Project = '',
    [string]$Godot = '',
    [switch]$NoWindow,
    [string]$Mod = '',
    [switch]$AllMods,
    [switch]$Smoke,
    [string]$SmokeOut = '',
    [switch]$Playtest,
    [int]$PlaytestSeconds = 0,
    [string]$PlaytestOut = '',
    [switch]$Progress,
    [string]$ProgressOut = '',
    [switch]$FreshProfile,
    [int]$Timeout = 0
)

$ErrorActionPreference = 'Stop'
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$SettingsJson = '{"current_profile_id":0,"settings":{"fullscreen":false,"volume":{"ambient":0.1,"master":0.1,"music":0.1,"sound":0.1}}}'

function Read-PlaytestRecipe([string]$Path) {
    $data = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($null -eq $data) { throw "$Path must contain a JSON object" }
    if ($null -eq $data.PSObject.Properties['character'] -or $data.character -isnot [string] -or $data.character.Trim() -eq '') {
        throw "$Path needs a non-empty string `"character`""
    }
    $items = @()
    if ($null -ne $data.PSObject.Properties['items']) {
        if ($null -eq $data.items -or $data.items -isnot [System.Array]) {
            throw "$Path `"items`" must be an array of strings"
        }
        foreach ($item in $data.items) {
            if ($item -isnot [string]) { throw "$Path `"items`" must be an array of strings" }
            if ($item.Trim() -ne '') { $items += $item.Trim() }
        }
    }
    $weapons = @()
    if ($null -ne $data.PSObject.Properties['weapons']) {
        if ($null -eq $data.weapons -or $data.weapons -isnot [System.Array]) {
            throw "$Path `"weapons`" must be an array of strings"
        }
        foreach ($weapon in $data.weapons) {
            if ($weapon -isnot [string]) { throw "$Path `"weapons`" must be an array of strings" }
            if ($weapon.Trim() -ne '') { $weapons += $weapon.Trim() }
        }
    }
    $challenges = @()
    if ($null -ne $data.PSObject.Properties['challenges']) {
        if ($null -eq $data.challenges -or $data.challenges -isnot [System.Array]) {
            throw "$Path `"challenges`" must be an array of strings"
        }
        foreach ($challenge in $data.challenges) {
            if ($challenge -isnot [string]) { throw "$Path `"challenges`" must be an array of strings" }
            if ($challenge.Trim() -ne '') { $challenges += $challenge.Trim() }
        }
    }
    $expectedItems = @()
    $expectedItemsSet = $false
    if ($null -ne $data.PSObject.Properties['expected_starting_items']) {
        $expectedItemsSet = $true
        if ($null -eq $data.expected_starting_items -or $data.expected_starting_items -isnot [System.Array]) {
            throw "$Path `"expected_starting_items`" must be an array of strings"
        }
        foreach ($expectedItem in $data.expected_starting_items) {
            if ($expectedItem -isnot [string]) { throw "$Path `"expected_starting_items`" must be an array of strings" }
            if ($expectedItem.Trim() -ne '') { $expectedItems += $expectedItem.Trim() }
        }
    }
    $expectedWeapons = @()
    $expectedWeaponsSet = $false
    if ($null -ne $data.PSObject.Properties['expected_starting_weapons']) {
        $expectedWeaponsSet = $true
        if ($null -eq $data.expected_starting_weapons -or $data.expected_starting_weapons -isnot [System.Array]) {
            throw "$Path `"expected_starting_weapons`" must be an array of strings"
        }
        foreach ($expectedWeapon in $data.expected_starting_weapons) {
            if ($expectedWeapon -isnot [string]) { throw "$Path `"expected_starting_weapons`" must be an array of strings" }
            if ($expectedWeapon.Trim() -ne '') { $expectedWeapons += $expectedWeapon.Trim() }
        }
    }
    $seconds = 12
    if ($null -ne $data.PSObject.Properties['seconds']) {
        if ($data.seconds -is [bool]) { throw "$Path `"seconds`" must be an integer >= 1" }
        $parsedSeconds = 0
        if (-not [int]::TryParse([string]$data.seconds, [ref]$parsedSeconds) -or $parsedSeconds -lt 1) {
            throw "$Path `"seconds`" must be an integer >= 1"
        }
        $seconds = $parsedSeconds
    }
    return [pscustomobject]@{
        character = $data.character.Trim()
        items = @($items)
        weapons = @($weapons)
        challenges = @($challenges)
        expectedStartingItems = @($expectedItems)
        expectedStartingItemsSet = $expectedItemsSet
        expectedStartingWeapons = @($expectedWeapons)
        expectedStartingWeaponsSet = $expectedWeaponsSet
        seconds = $seconds
    }
}

function Set-ModLoaderDisabledMods([string]$ProjectPath, [string[]]$Disabled) {
    if ($null -eq $Disabled -or $Disabled.Count -eq 0) { return $null }
    $optionsPath = Join-Path (Join-Path (Join-Path (Join-Path (Join-Path $ProjectPath 'addons') 'mod_loader') 'options') 'profiles') 'editor.tres'
    if (-not (Test-Path -LiteralPath $optionsPath -PathType Leaf)) {
        Write-Host 'warn: ModLoader editor options profile not found; unrelated mods can still log during scan'
        return $null
    }
    try {
        $original = [System.IO.File]::ReadAllBytes($optionsPath)
        $text = [System.IO.File]::ReadAllText($optionsPath)
    }
    catch {
        Write-Host "warn: cannot read ModLoader editor options profile: $($_.Exception.Message)"
        return $null
    }
    $quoted = @($Disabled | Sort-Object | ForEach-Object { '"' + $_ + '"' })
    $replacement = 'disabled_mods = [ ' + ($quoted -join ', ') + ' ]'
    $regex = New-Object -TypeName System.Text.RegularExpressions.Regex -ArgumentList '(?m)^disabled_mods\s*=\s*\[[^\]]*\]'
    $newText = $regex.Replace($text, $replacement, 1)
    if ($newText -eq $text) {
        Write-Host 'warn: disabled_mods line not found in ModLoader editor options profile; scan isolation may be incomplete'
        return $null
    }
    try {
        [System.IO.File]::WriteAllText($optionsPath, $newText, $Utf8NoBom)
    }
    catch {
        Write-Host "warn: cannot patch ModLoader editor options profile: $($_.Exception.Message)"
        return $null
    }
    return [pscustomobject]@{ Path = $optionsPath; Bytes = $original }
}

function Restore-ModLoaderDisabledMods($Backup) {
    if ($null -eq $Backup) { return }
    try {
        [System.IO.File]::WriteAllBytes($Backup.Path, $Backup.Bytes)
    }
    catch {
        Write-Host "ERROR: cannot restore ModLoader editor options profile $($Backup.Path): $($_.Exception.Message)"
    }
}

if ($env:OS -ne 'Windows_NT') {
    Write-Host 'ERROR: launch_test.ps1 targets Windows; use launch_test.py or launch_test.sh on this host'
    exit 2
}

$modeCount = 0
if ($Smoke) { $modeCount++ }
if ($Playtest) { $modeCount++ }
if ($Progress) { $modeCount++ }
if ($modeCount -gt 1) {
    Write-Host 'ERROR: -Smoke, -Playtest, and -Progress are mutually exclusive'
    exit 2
}
if ($PSBoundParameters.ContainsKey('PlaytestSeconds') -and $PlaytestSeconds -lt 1) {
    Write-Host 'ERROR: -PlaytestSeconds must be at least 1'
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
if ($FreshProfile) {
    $isolatedGameData = Join-Path $testUser 'Brotato'
    if (Test-Path -LiteralPath $isolatedGameData) {
        Remove-Item -LiteralPath $isolatedGameData -Recurse -Force
    }
    Write-Host "fresh profile: cleared $isolatedGameData"
}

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

$envSmoke = $env:BROTATO_SMOKE_TEST
$envSmokeOut = $env:BROTATO_SMOKE_TEST_OUT
$envSmokeMod = $env:BROTATO_SMOKE_TEST_MOD
$envPlaytest = $env:BROTATO_PLAYTEST
$envPlaytestOut = $env:BROTATO_PLAYTEST_OUT
$envPlaytestSeconds = $env:BROTATO_PLAYTEST_SECONDS
$envPlaytestMod = $env:BROTATO_PLAYTEST_MOD
$envPlaytestCharacter = $env:BROTATO_PLAYTEST_CHARACTER
$envPlaytestItems = $env:BROTATO_PLAYTEST_ITEMS
$envPlaytestWeapons = $env:BROTATO_PLAYTEST_WEAPONS
$envProgress = $env:BROTATO_PROGRESS_TEST
$envProgressOut = $env:BROTATO_PROGRESS_TEST_OUT
$envProgressMod = $env:BROTATO_PROGRESS_TEST_MOD
$envProgressCharacter = $env:BROTATO_PROGRESS_TEST_CHARACTER
$envProgressChallenges = $env:BROTATO_PROGRESS_TEST_CHALLENGES
$envProgressExpectedItems = $env:BROTATO_PROGRESS_TEST_EXPECTED_ITEMS
$envProgressExpectedWeapons = $env:BROTATO_PROGRESS_TEST_EXPECTED_WEAPONS

$modsDir = $null
foreach ($candidate in @((Join-Path $workspacePath 'mods-unpacked'), (Join-Path $projectPath 'mods-unpacked'))) {
    if (Test-Path -LiteralPath $candidate -PathType Container) { $modsDir = $candidate; break }
}
$modDeps = @{}
$modDirs = @{}
if ($null -ne $modsDir) {
    foreach ($entry in @(Get-ChildItem -LiteralPath $modsDir -Directory -Force -ErrorAction SilentlyContinue)) {
        if ($entry.Name.StartsWith('.')) { continue }
        $manifest = Join-Path $entry.FullName 'manifest.json'
        if (-not (Test-Path -LiteralPath $manifest -PathType Leaf)) { continue }
        $deps = @()
        try {
            $data = Get-Content -LiteralPath $manifest -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($null -ne $data.PSObject.Properties['dependencies'] -and $null -ne $data.dependencies) {
                $deps = @($data.dependencies | Where-Object { $_ -is [string] })
            }
        }
        catch { }
        $modDeps[$entry.Name] = @($deps)
        $modDirs[$entry.Name] = $entry.FullName
    }
}

$targetMod = $Mod.Trim()
$activeMods = @{}
foreach ($modId in $modDeps.Keys) { $activeMods[$modId] = $true }
if ($targetMod -ne '') {
    if (-not $modDeps.ContainsKey($targetMod)) {
        Write-Host "ERROR: unknown mod for -Mod: $targetMod"
        exit 2
    }
    $closure = @{}
    $missing = New-Object System.Collections.Generic.List[string]
    $stack = New-Object System.Collections.Stack
    $stack.Push($targetMod)
    while ($stack.Count -gt 0) {
        $current = [string]$stack.Pop()
        if ($closure.ContainsKey($current)) { continue }
        if (-not $modDeps.ContainsKey($current)) {
            if (-not $missing.Contains($current)) { $missing.Add($current) }
            continue
        }
        $closure[$current] = $true
        foreach ($dep in @($modDeps[$current])) {
            if (-not $modDeps.ContainsKey($dep)) {
                if (-not $missing.Contains($dep)) { $missing.Add($dep) }
            }
            elseif (-not $closure.ContainsKey($dep)) {
                $stack.Push($dep)
            }
        }
    }
    if ($missing.Count -gt 0) {
        Write-Host "ERROR: -Mod $targetMod has missing required dependencies: $($missing -join ', ')"
        exit 1
    }
    if (-not $AllMods) { $activeMods = $closure }
}

$profilePath = $null
if ($modDeps.Count -gt 0) {
    $entries = [ordered]@{}
    foreach ($id in @($modDeps.Keys | Sort-Object)) {
        if ($activeMods.ContainsKey($id)) {
            $entries[$id] = [ordered]@{ is_active = $true; current_config = 'default' }
        }
        else {
            $entries[$id] = [ordered]@{ is_active = $false }
        }
    }
    $profilePath = Join-Path (Join-Path $testUser 'Brotato') 'mod_user_profiles.json'
    try {
        $profile = [ordered]@{
            current_profile = 'default'
            profiles = [ordered]@{
                default = [ordered]@{ mod_list = $entries }
            }
        }
        $profileJson = ($profile | ConvertTo-Json -Depth 10) -replace "`r`n", "`n"
        [System.IO.File]::WriteAllText($profilePath, ($profileJson + "`n"), $Utf8NoBom)
    }
    catch {
        Write-Host "ERROR: could not write the isolated ModLoader user profile under $testUser"
        exit 2
    }
}

$disabledMods = @()
if ($targetMod -ne '' -and -not $AllMods) {
    $disabledMods = @($modDeps.Keys | Where-Object { -not $activeMods.ContainsKey($_) } | Sort-Object)
}

$playtestSeconds = 12
$recipe = $null
$recipePath = $null
if ($Playtest -or $Progress) {
    if ($targetMod -ne '') {
        $recipePath = Join-Path $modDirs[$targetMod] '.brotato-playtest.json'
        if (Test-Path -LiteralPath $recipePath -PathType Leaf) {
            try {
                $recipe = Read-PlaytestRecipe $recipePath
            }
            catch {
                Write-Host "ERROR: invalid playtest recipe: $($_.Exception.Message)"
                exit 1
            }
        }
        else {
            Write-Host "warn: no playtest recipe at $recipePath; using helper defaults/env"
        }
    }
    if ($Playtest) {
        if ($PSBoundParameters.ContainsKey('PlaytestSeconds')) {
            $playtestSeconds = $PlaytestSeconds
        }
        elseif ($null -ne $envPlaytestSeconds -and $envPlaytestSeconds -ne '') {
            $parsedSeconds = 0
            if (-not [int]::TryParse($envPlaytestSeconds, [ref]$parsedSeconds) -or $parsedSeconds -lt 1) {
                Write-Host 'ERROR: BROTATO_PLAYTEST_SECONDS must be an integer >= 1'
                exit 2
            }
            $playtestSeconds = $parsedSeconds
        }
        elseif ($null -ne $recipe) {
            $playtestSeconds = $recipe.seconds
        }
    }
}

$resultPath = $null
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
elseif ($Playtest) {
    if ($PlaytestOut -eq '') {
        $resultPath = Join-Path $workspacePath '.tools\test-results\playtest.json'
    }
    else {
        $resultPath = $PlaytestOut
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
    if ($Timeout -eq 0) { $Timeout = $playtestSeconds + 30 }
}
elseif ($Progress) {
    if ($ProgressOut -eq '') {
        $resultPath = Join-Path $workspacePath '.tools\test-results\progress.json'
    }
    else {
        $resultPath = $ProgressOut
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
if ($modDeps.Count -gt 0) {
    if ($targetMod -ne '') {
        $mode = if ($AllMods) { 'all' } else { 'isolated' }
        Write-Host "mods: $mode target=$targetMod active=$($activeMods.Count)"
    }
    else {
        Write-Host "mods: all active=$($activeMods.Count)"
    }
    Write-Host ("active mods: " + ((@($activeMods.Keys) | Sort-Object) -join ', '))
    Write-Host "mod profile: $profilePath"
    if ($disabledMods.Count -gt 0) {
        Write-Host "modloader scan isolation: disabled $($disabledMods.Count) unrelated mod(s) via editor options"
    }
}
else {
    Write-Host 'mods: none (no mods-unpacked/ manifest found)'
}
if ($null -ne $recipe) {
    Write-Host "test recipe: $recipePath"
    if ($Playtest) { Write-Host "playtest seconds: $playtestSeconds" }
}
if ($Smoke) { Write-Host "smoke result: $resultPath" }
elseif ($Playtest) { Write-Host "playtest result: $resultPath" }
elseif ($Progress) { Write-Host "progress result: $resultPath" }
Write-Host "logs: $testUser\Brotato\logs\"

$argString = '--path "' + $projectPath + '"'
if ($NoWindow) { $argString += ' --no-window' }

$modOptionsBackup = Set-ModLoaderDisabledMods $projectPath $disabledMods
$oldAppData = $env:APPDATA
$process = $null
try {
    $env:APPDATA = $testUser
    if ($Smoke) {
        $env:BROTATO_SMOKE_TEST = '1'
        $env:BROTATO_SMOKE_TEST_OUT = $resultPath
        if ($targetMod -ne '') { $env:BROTATO_SMOKE_TEST_MOD = $targetMod }
    }
    elseif ($Playtest) {
        $env:BROTATO_PLAYTEST = '1'
        $env:BROTATO_PLAYTEST_OUT = $resultPath
        $env:BROTATO_PLAYTEST_SECONDS = [string]$playtestSeconds
        if ($targetMod -ne '') { $env:BROTATO_PLAYTEST_MOD = $targetMod }
        if ($null -ne $recipe) {
            if ($null -eq $envPlaytestCharacter) { $env:BROTATO_PLAYTEST_CHARACTER = $recipe.character }
            if ($null -eq $envPlaytestItems) { $env:BROTATO_PLAYTEST_ITEMS = ($recipe.items -join ',') }
            if ($null -eq $envPlaytestWeapons) { $env:BROTATO_PLAYTEST_WEAPONS = ($recipe.weapons -join ',') }
        }
    }
    elseif ($Progress) {
        $env:BROTATO_PROGRESS_TEST = '1'
        $env:BROTATO_PROGRESS_TEST_OUT = $resultPath
        if ($targetMod -ne '') { $env:BROTATO_PROGRESS_TEST_MOD = $targetMod }
        if ($null -ne $recipe) {
            if ($null -eq $envProgressCharacter) { $env:BROTATO_PROGRESS_TEST_CHARACTER = $recipe.character }
            if ($null -eq $envProgressChallenges -and $recipe.challenges.Count -gt 0) {
                $env:BROTATO_PROGRESS_TEST_CHALLENGES = ($recipe.challenges -join ',')
            }
            if ($null -eq $envProgressExpectedItems -and $recipe.expectedStartingItemsSet) {
                $expectedItemsValue = ($recipe.expectedStartingItems -join ',')
                if ($expectedItemsValue -eq '') { $expectedItemsValue = '__BROTATO_EMPTY__' }
                $env:BROTATO_PROGRESS_TEST_EXPECTED_ITEMS = $expectedItemsValue
            }
            if ($null -eq $envProgressExpectedWeapons -and $recipe.expectedStartingWeaponsSet) {
                $expectedWeaponsValue = ($recipe.expectedStartingWeapons -join ',')
                if ($expectedWeaponsValue -eq '') { $expectedWeaponsValue = '__BROTATO_EMPTY__' }
                $env:BROTATO_PROGRESS_TEST_EXPECTED_WEAPONS = $expectedWeaponsValue
            }
        }
    }
    $process = Start-Process -FilePath $godotPath -ArgumentList $argString -WorkingDirectory $projectPath -PassThru -NoNewWindow
}
catch {
    Restore-ModLoaderDisabledMods $modOptionsBackup
    Write-Host "ERROR: cannot start Godot: $($_.Exception.Message)"
    exit 2
}
finally {
    $env:APPDATA = $oldAppData
    $env:BROTATO_SMOKE_TEST = $envSmoke
    $env:BROTATO_SMOKE_TEST_OUT = $envSmokeOut
    $env:BROTATO_SMOKE_TEST_MOD = $envSmokeMod
    $env:BROTATO_PLAYTEST = $envPlaytest
    $env:BROTATO_PLAYTEST_OUT = $envPlaytestOut
    $env:BROTATO_PLAYTEST_SECONDS = $envPlaytestSeconds
    $env:BROTATO_PLAYTEST_MOD = $envPlaytestMod
    $env:BROTATO_PLAYTEST_CHARACTER = $envPlaytestCharacter
    $env:BROTATO_PLAYTEST_ITEMS = $envPlaytestItems
    $env:BROTATO_PLAYTEST_WEAPONS = $envPlaytestWeapons
    $env:BROTATO_PROGRESS_TEST = $envProgress
    $env:BROTATO_PROGRESS_TEST_OUT = $envProgressOut
    $env:BROTATO_PROGRESS_TEST_MOD = $envProgressMod
    $env:BROTATO_PROGRESS_TEST_CHARACTER = $envProgressCharacter
    $env:BROTATO_PROGRESS_TEST_CHALLENGES = $envProgressChallenges
    $env:BROTATO_PROGRESS_TEST_EXPECTED_ITEMS = $envProgressExpectedItems
    $env:BROTATO_PROGRESS_TEST_EXPECTED_WEAPONS = $envProgressExpectedWeapons
}

$timedOut = $false
try {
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
}
finally {
    Restore-ModLoaderDisabledMods $modOptionsBackup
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

if ($Playtest) {
    $resultOk = $false
    if (-not (Test-Path -LiteralPath $resultPath -PathType Leaf)) {
        Write-Host "PLAYTEST FAIL: no result file written (timedOut=$timedOut, exit=$($process.ExitCode))"
    }
    else {
        $result = $null
        try {
            $result = Get-Content -LiteralPath $resultPath -Raw -Encoding UTF8 | ConvertFrom-Json
        }
        catch {
            Write-Host "PLAYTEST FAIL: cannot read result: $($_.Exception.Message)"
        }
        if ($null -ne $result) {
            $json = $result | ConvertTo-Json -Depth 10
            Write-Host "PLAYTEST: $json"
            $resultOk = ($result.ok -eq $true)
            if (-not $resultOk) { Write-Host 'PLAYTEST FAIL: result ok is not true' }
        }
    }

    $logs = @()
    foreach ($name in @('godot.log', 'modloader.log')) {
        $file = Get-ChildItem -LiteralPath $testUser -Recurse -File -Filter $name -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if ($null -ne $file) { $logs += $file }
    }
    $errors = New-Object System.Collections.Generic.List[string]
    foreach ($log in $logs) {
        try {
            $lines = Get-Content -LiteralPath $log.FullName -Encoding UTF8 -ErrorAction Stop
        }
        catch {
            $errors.Add(("{0}: cannot read: {1}" -f $log.Name, $_.Exception.Message)) | Out-Null
            continue
        }
        foreach ($line in $lines) {
            if ($log.Name -eq 'modloader.log') {
                $isError = ($line -cmatch '(^|\s)(ERROR|FATAL)\b')
            }
            else {
                $isError = ($line -cmatch '^(SCRIPT ERROR:|Parse Error:|ERROR:|FATAL)')
            }
            if (-not $isError) { continue }
            if ($line -match 'Condition "_first != nullptr" is true\.|ObjectDB instances leaked at exit|Resources still in use at exit|There are still MemoryPool allocs in use at exit|CrashReporter: Failed to find engine logs') { continue }
            $errors.Add(("{0}: {1}" -f $log.Name, $line)) | Out-Null
        }
    }
    if ($logs.Count -gt 0) {
        Write-Host ("PLAYTEST logs: " + (($logs | ForEach-Object { $_.FullName }) -join ', '))
    }
    else {
        Write-Host "PLAYTEST FAIL: no godot.log or modloader.log under $testUser"
    }
    if ($errors.Count -gt 0) {
        Write-Host "PLAYTEST LOG ERRORS ($($errors.Count)):"
        foreach ($line in $errors) { Write-Host "  $line" }
    }
    elseif ($logs.Count -gt 0) {
        Write-Host 'PLAYTEST logs clean'
    }
    if ($timedOut) { Write-Host 'PLAYTEST FAIL: timed out' }
    if ($resultOk -and -not $timedOut -and $logs.Count -gt 0 -and $errors.Count -eq 0) {
        Write-Host 'PLAYTEST OK'
        exit 0
    }
    exit 1
}

if ($Progress) {
    $resultOk = $false
    if (-not (Test-Path -LiteralPath $resultPath -PathType Leaf)) {
        Write-Host "PROGRESS FAIL: no result file written (timedOut=$timedOut, exit=$($process.ExitCode))"
    }
    else {
        $result = $null
        try {
            $result = Get-Content -LiteralPath $resultPath -Raw -Encoding UTF8 | ConvertFrom-Json
        }
        catch {
            Write-Host "PROGRESS FAIL: cannot read result: $($_.Exception.Message)"
        }
        if ($null -ne $result) {
            $json = $result | ConvertTo-Json -Depth 10
            Write-Host "PROGRESS: $json"
            $resultOk = ($result.ok -eq $true)
            if (-not $resultOk) { Write-Host 'PROGRESS FAIL: result ok is not true' }
        }
    }

    $logs = @()
    foreach ($name in @('godot.log', 'modloader.log')) {
        $file = Get-ChildItem -LiteralPath $testUser -Recurse -File -Filter $name -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if ($null -ne $file) { $logs += $file }
    }
    $errors = New-Object System.Collections.Generic.List[string]
    foreach ($log in $logs) {
        try {
            $lines = Get-Content -LiteralPath $log.FullName -Encoding UTF8 -ErrorAction Stop
        }
        catch {
            $errors.Add(("{0}: cannot read: {1}" -f $log.Name, $_.Exception.Message)) | Out-Null
            continue
        }
        foreach ($line in $lines) {
            if ($log.Name -eq 'modloader.log') {
                $isError = ($line -cmatch '(^|\s)(ERROR|FATAL)\b')
            }
            else {
                $isError = ($line -cmatch '^(SCRIPT ERROR:|Parse Error:|ERROR:|FATAL)')
            }
            if (-not $isError) { continue }
            if ($line -match 'Condition "_first != nullptr" is true\.|ObjectDB instances leaked at exit|Resources still in use at exit|There are still MemoryPool allocs in use at exit|CrashReporter: Failed to find engine logs') { continue }
            $errors.Add(("{0}: {1}" -f $log.Name, $line)) | Out-Null
        }
    }
    if ($logs.Count -gt 0) {
        Write-Host ("PROGRESS logs: " + (($logs | ForEach-Object { $_.FullName }) -join ', '))
    }
    else {
        Write-Host "PROGRESS FAIL: no godot.log or modloader.log under $testUser"
    }
    if ($errors.Count -gt 0) {
        Write-Host "PROGRESS LOG ERRORS ($($errors.Count)):"
        foreach ($line in $errors) { Write-Host "  $line" }
    }
    elseif ($logs.Count -gt 0) {
        Write-Host 'PROGRESS logs clean'
    }
    if ($timedOut) { Write-Host 'PROGRESS FAIL: timed out' }
    if ($resultOk -and -not $timedOut -and $logs.Count -gt 0 -and $errors.Count -eq 0) {
        Write-Host 'PROGRESS OK'
        exit 0
    }
    exit 1
}

if ($timedOut) { exit 0 }
if ($null -ne $process.ExitCode) { exit $process.ExitCode }
exit 2
