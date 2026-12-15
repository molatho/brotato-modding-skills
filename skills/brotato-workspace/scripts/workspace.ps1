# workspace.ps1 - create and manage a Brotato modding workspace (standard layout).
# Uses only built-in PowerShell (Windows PowerShell 5.1+ / PowerShell 7).
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File workspace.ps1 init  [workspace-root] [-NoLink]
#   powershell -ExecutionPolicy Bypass -File workspace.ps1 link  [workspace-root]
#   powershell -ExecutionPolicy Bypass -File workspace.ps1 sync  [workspace-root]
#   powershell -ExecutionPolicy Bypass -File workspace.ps1 check [workspace-root]
#   powershell -ExecutionPolicy Bypass -File workspace.ps1 stage-imports [workspace-root]
#   powershell -ExecutionPolicy Bypass -File workspace.ps1 deps add <git-url> [workspace-root]
#   powershell -ExecutionPolicy Bypass -File workspace.ps1 deps sync|link|list [workspace-root]
#   powershell -ExecutionPolicy Bypass -File workspace.ps1 mods list [workspace-root]
#   powershell -ExecutionPolicy Bypass -File workspace.ps1 mods new <Namespace> <Name> [workspace-root]
#
# Commands:
#   init           create dirs, .brotato.json, .gitignore entries and the editor link
#   link           (re)create .game/mods-unpacked -> ../mods-unpacked (junction)
#   sync           fallback: copy mods-unpacked/ into .game/mods-unpacked/ (additive)
#   check          verify the layout
#   stage-imports  copy the import-cache files your mods need from .game/.import into .import
#   deps add       git-clone a dependency repository into .deps/, link its mod folders into
#                  mods-unpacked/, record the URL in .brotato.json ("deps" array)
#   deps sync      clone missing repos listed in .brotato.json and pull existing ones
#   deps link      (re)create links for clones already under .deps/
#   deps list      show listed repositories and linked dependency mods
#   mods list      show real (non-link) own mods with version, deps and recipe state
#   mods new       create a minimal own-mod shell (manifest, mod_main, playtest recipe, changelog)
#
# Standard layout (paths relative to root; default root = current directory):
#   .game/ .tools/ .deps/ .import/ mods-unpacked/ dist/ .brotato.json

param(
    [Parameter(Position = 0)]
    [string]$Command,
    [Parameter(Position = 1)]
    [string]$Root,
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$Rest = @(),
    [switch]$NoLink
)

$ErrorActionPreference = 'Stop'

$DirGame = '.game'
$DirTools = '.tools'
$DirMods = 'mods-unpacked'
$DirImport = '.import'
$DirDist = 'dist'
$DirDeps = '.deps'
$MarkerName = '.brotato.json'
$GitignoreLines = @('.game/', '.tools/', '.import/', 'dist/', '.deps/')
$PlaytestRecipe = '.brotato-playtest.json'
$PublishMetadata = '.brotato-publish.json'
$DefaultModLoaderVersion = '6.3.0'
$DefaultGameVersion = '1.2.0.6'
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Test-IsLink([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if ($null -eq $item) { return $false }
    return [bool]($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint)
}

function Write-Marker([string]$Root) {
    $path = Join-Path $Root $MarkerName
    if (Test-Path -LiteralPath $path) { return 'exists (left as is)' }
    $data = [ordered]@{
        layout = 'standard'
        paths = [ordered]@{
            game = '.game'
            tools = '.tools'
            mods = 'mods-unpacked'
            import = '.import'
            dist = 'dist'
            deps = '.deps'
        }
        editor_mods = 'link'
        deps = @()
    } | ConvertTo-Json -Depth 5
    [System.IO.File]::WriteAllText($path, ($data + "`n"), $Utf8NoBom)
    return 'created'
}

function Update-Gitignore([string]$Root) {
    $path = Join-Path $Root '.gitignore'
    $existing = @()
    if (Test-Path -LiteralPath $path) { $existing = @(Get-Content -LiteralPath $path -Encoding UTF8) }
    $added = @($GitignoreLines | Where-Object { $existing -notcontains $_ })
    if ($added.Count -eq 0) { return @() }
    $out = @($existing)
    if ($out.Count -gt 0 -and $out[-1].Trim() -ne '') { $out += '' }
    $out += '# Brotato modding workspace (generated; see .brotato.json)'
    $out += $added
    [System.IO.File]::WriteAllText($path, (($out -join "`n") + "`n"), $Utf8NoBom)
    return $added
}

function New-EditorLink([string]$Root) {
    $game = Join-Path $Root $DirGame
    $link = Join-Path $game 'mods-unpacked'
    $target = Join-Path $Root $DirMods
    if (Test-Path -LiteralPath $link) {
        $kind = if (Test-IsLink $link) { 'link' } else { 'directory' }
        return "exists ($kind, left as is): $link"
    }
    if (-not (Test-Path -LiteralPath $game -PathType Container)) { return 'skipped: .game/ is missing' }
    if (-not (Test-Path -LiteralPath $target -PathType Container)) { return 'skipped: mods-unpacked/ is missing' }
    try {
        New-Item -ItemType Junction -Path $link -Target $target | Out-Null
    }
    catch {
        try {
            & cmd /c mklink /J "$link" "$target" | Out-Null
            if ($LASTEXITCODE -ne 0) { return 'FAILED (use sync mode instead)' }
        }
        catch {
            return "FAILED (use sync mode instead): $($_.Exception.Message)"
        }
    }
    if (-not (Test-Path -LiteralPath $link)) { return 'FAILED (use sync mode instead)' }
    return "created: $link -> $target"
}

function Sync-Mods([string]$Root) {
    $src = Join-Path $Root $DirMods
    $game = Join-Path $Root $DirGame
    $dst = Join-Path $game 'mods-unpacked'
    if (-not (Test-Path -LiteralPath $src -PathType Container)) { return 'skipped: mods-unpacked/ is missing' }
    if (-not (Test-Path -LiteralPath $game -PathType Container)) { return 'skipped: .game/ is missing' }
    if ((Test-Path -LiteralPath $dst) -and (Test-IsLink $dst)) { return 'skipped: .game/mods-unpacked is a link (link mode is active)' }
    New-Item -ItemType Directory -Force -Path $dst | Out-Null
    Copy-Item -Path (Join-Path $src '*') -Destination $dst -Recurse -Force
    return 'copied mods-unpacked/ -> .game/mods-unpacked/ (additive; stale files are kept)'
}

function Stage-Imports([string]$Root) {
    $mods = Join-Path $Root $DirMods
    $gameCache = Join-Path (Join-Path $Root $DirGame) '.import'
    $out = Join-Path $Root $DirImport
    if (-not (Test-Path -LiteralPath $gameCache -PathType Container)) {
        Write-Host 'skipped: .game/.import/ is missing (open the project in Godot first)'
        return
    }
    New-Item -ItemType Directory -Force -Path $out | Out-Null

    $sidecars = @()
    $depNames = @()
    if (Test-Path -LiteralPath $mods -PathType Container) {
        foreach ($d in @(Get-ChildItem -LiteralPath $mods -Directory)) {
            if (Test-IsLink $d.FullName) {
                $depNames += $d.Name
                continue
            }
            $sidecars += @(Get-ChildItem -LiteralPath $d.FullName -Recurse -Filter '*.import' -File)
        }
    }
    $gameMods = Join-Path (Join-Path $Root $DirGame) 'mods-unpacked'
    if ((Test-Path -LiteralPath $gameMods -PathType Container) -and -not (Test-IsLink $gameMods)) {
        foreach ($d in @(Get-ChildItem -LiteralPath $gameMods -Directory)) {
            if ($depNames -contains $d.Name) { continue }
            $sidecars += @(Get-ChildItem -LiteralPath $d.FullName -Recurse -Filter '*.import' -File)
        }
    }

    $names = @()
    foreach ($sc in $sidecars) {
        $text = Get-Content -LiteralPath $sc.FullName -Raw -Encoding UTF8
        foreach ($m in [regex]::Matches($text, 'res://\.import/([^"]+)')) {
            $names += $m.Groups[1].Value
        }
    }
    $names = @($names | Sort-Object -Unique)

    $copied = 0
    $missing = @()
    foreach ($n in $names) {
        $src = Join-Path $gameCache $n
        if (Test-Path -LiteralPath $src -PathType Leaf) {
            Copy-Item -LiteralPath $src -Destination (Join-Path $out $n) -Force
            $copied++
        }
        else {
            $missing += $n
        }
    }

    Write-Host "import cache entries referenced by mod sidecars: $($names.Count)"
    Write-Host "copied to .import/: $copied"
    if ($missing.Count -gt 0) {
        Write-Host "missing from .game/.import/: $($missing.Count)"
        $missing | Select-Object -First 10 | ForEach-Object { Write-Host "  - $_" }
    }
    if ($sidecars.Count -eq 0) {
        Write-Host 'note: no .import sidecars found under mods-unpacked/ - open the project in Godot first'
    }
}

function Invoke-Git([string[]]$GitArgs) {
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $null = & git @GitArgs 2>$null
        return $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previous
    }
}

function Get-DepUrls([string]$Root) {
    $path = Join-Path $Root $MarkerName
    $urls = @()
    if (Test-Path -LiteralPath $path -PathType Leaf) {
        try {
            $m = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
            $prop = $m.PSObject.Properties['deps']
            if ($null -ne $prop -and $null -ne $prop.Value) {
                foreach ($u in @($prop.Value)) {
                    if ($u -is [string] -and ($urls -notcontains $u)) { $urls += $u }
                }
            }
        }
        catch { }
    }
    return $urls
}

function Set-DepUrls([string]$Root, [string[]]$Urls) {
    $path = Join-Path $Root $MarkerName
    $m = $null
    if (Test-Path -LiteralPath $path -PathType Leaf) {
        try { $m = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json }
        catch { $m = $null }
    }
    if ($null -eq $m) {
        $m = [pscustomobject]@{
            layout = 'standard'
            paths = [pscustomobject]@{
                game = '.game'
                tools = '.tools'
                mods = 'mods-unpacked'
                import = '.import'
                dist = 'dist'
                deps = '.deps'
            }
            editor_mods = 'link'
            deps = @()
        }
    }
    if ($null -eq $m.PSObject.Properties['deps']) {
        $m | Add-Member -NotePropertyName deps -NotePropertyValue @() -Force
    }
    $m.deps = @($Urls)
    $json = $m | ConvertTo-Json -Depth 10
    [System.IO.File]::WriteAllText($path, ($json + "`n"), $Utf8NoBom)
}

function Get-RepoSlug([string]$Url) {
    $s = $Url.Trim().TrimEnd('/')
    if ($s.EndsWith('.git')) { $s = $s.Substring(0, $s.Length - 4) }
    if ($s -match '://') {
        $path = ($s -split '://', 2)[1]
        $parts = $path -split '/', 2
        if ($parts.Count -gt 1) { $path = $parts[1] }
    }
    elseif ($s -match '^[^@]+@[^:]+:') {
        $path = ($s -split ':', 2)[1]
    }
    else {
        $path = $s -replace '\\', '/'
    }
    $parts = @($path -split '/' | Where-Object { $_ -ne '' })
    if ($parts.Count -ge 2) { $slug = "$($parts[-2])-$($parts[-1])" }
    elseif ($parts.Count -eq 1) { $slug = $parts[0] }
    else { $slug = 'dependency' }
    return ($slug -replace '[^A-Za-z0-9._-]', '-')
}

function Add-GitignoreExtra([string]$Root, [string[]]$Lines) {
    $path = Join-Path $Root '.gitignore'
    $existing = @()
    if (Test-Path -LiteralPath $path -PathType Leaf) { $existing = @(Get-Content -LiteralPath $path -Encoding UTF8) }
    $new = @()
    foreach ($line in $Lines) {
        if ($line -and ($existing -notcontains $line)) {
            $new += $line
            $existing += $line
        }
    }
    if ($new.Count -eq 0) { return }
    $suffix = "`n# Brotato dependency links (generated)`n" + ($new -join "`n") + "`n"
    [System.IO.File]::AppendAllText($path, $suffix, $Utf8NoBom)
}

function Link-DependencyMods([string]$Root) {
    $depsDir = Join-Path $Root $DirDeps
    $modsDir = Join-Path $Root $DirMods
    if (-not (Test-Path -LiteralPath $depsDir -PathType Container)) {
        Write-Host 'no .deps/ directory; add a repository with: deps add <url>'
        return
    }
    New-Item -ItemType Directory -Force -Path $modsDir | Out-Null

    $linked = 0
    $already = 0
    $conflicts = 0
    $repos = @(Get-ChildItem -LiteralPath $depsDir -Directory | Where-Object { -not $_.Name.StartsWith('.') })
    foreach ($repo in $repos) {
        $manifests = @(Get-ChildItem -LiteralPath $repo.FullName -Recurse -Filter 'manifest.json' -File -ErrorAction SilentlyContinue)
        foreach ($mf in $manifests) {
            if ($mf.FullName -match '[\\/]\.git[\\/]') { continue }
            $modSource = $mf.Directory.FullName
            if (-not (Test-Path -LiteralPath (Join-Path $modSource 'mod_main.gd') -PathType Leaf)) { continue }
            $name = Split-Path -Leaf $modSource
            try {
                $manifest = Get-Content -LiteralPath $mf.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
                if ($manifest.namespace -is [string] -and $manifest.name -is [string] -and $manifest.namespace -and $manifest.name) {
                    $name = "$($manifest.namespace)-$($manifest.name)"
                }
            }
            catch { }
            $target = Join-Path $modsDir $name
            if (Test-Path -LiteralPath $target) {
                if (Test-IsLink $target) { $already++ }
                else {
                    $conflicts++
                    Write-Host "warn: $target is a real directory, not a dependency link; left as is"
                }
                continue
            }
            try {
                New-Item -ItemType Junction -Path $target -Target $modSource | Out-Null
            }
            catch {
                try {
                    & cmd /c mklink /J "$target" "$modSource" | Out-Null
                    if ($LASTEXITCODE -ne 0) { Write-Host "ERROR: could not link $target"; continue }
                }
                catch {
                    Write-Host "ERROR: could not link $target"
                    continue
                }
            }
            if (-not (Test-Path -LiteralPath $target)) { Write-Host "ERROR: could not link $target"; continue }
            $linked++
            Write-Host "linked dependency: $target -> $modSource"
        }
    }

    $linkNames = @(Get-ChildItem -LiteralPath $modsDir -Directory -ErrorAction SilentlyContinue | Where-Object { Test-IsLink $_.FullName } | ForEach-Object { "$DirMods/$($_.Name)" })
    Add-GitignoreExtra -Root $Root -Lines (@("$DirDeps/") + $linkNames)
    Write-Host "dependency mods linked: $linked (already present: $already, conflicts: $conflicts)"
}

function Report-MissingDeps([string]$Root) {
    $modsDir = Join-Path $Root $DirMods
    if (-not (Test-Path -LiteralPath $modsDir -PathType Container)) { return }
    $present = @(Get-ChildItem -LiteralPath $modsDir -Directory | ForEach-Object { $_.Name })
    $missing = @()
    foreach ($dir in @(Get-ChildItem -LiteralPath $modsDir -Directory)) {
        $mf = Join-Path $dir.FullName 'manifest.json'
        if (-not (Test-Path -LiteralPath $mf -PathType Leaf)) { continue }
        try {
            $m = Get-Content -LiteralPath $mf -Raw -Encoding UTF8 | ConvertFrom-Json
        }
        catch { continue }
        $depsProp = $m.PSObject.Properties['dependencies']
        if ($null -eq $depsProp -or $null -eq $depsProp.Value) { continue }
        foreach ($dep in @($depsProp.Value)) {
            if ($present -notcontains $dep) { $missing += "$($dir.Name) -> $dep" }
        }
    }
    if ($missing.Count -gt 0) {
        Write-Host 'warn: missing required mod dependencies:'
        $missing | Sort-Object -Unique | ForEach-Object { Write-Host "  $_" }
    }
}

function Invoke-DepsAdd([string]$Root, [string]$Url) {
    if ([string]::IsNullOrWhiteSpace($Url)) {
        Write-Host 'ERROR: deps add needs a git repository URL'
        return 2
    }
    if (-not (Test-Path -LiteralPath $Root -PathType Container)) {
        Write-Host "ERROR: workspace root does not exist: $Root"
        return 2
    }
    if (-not (Test-Path -LiteralPath (Join-Path $Root $MarkerName) -PathType Leaf)) {
        Write-Host 'ERROR: .brotato.json not found; run init first'
        return 1
    }
    New-Item -ItemType Directory -Force -Path (Join-Path $Root $DirDeps) | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $Root $DirMods) | Out-Null

    $slug = Get-RepoSlug $Url
    $dest = Join-Path (Join-Path $Root $DirDeps) $slug
    if (Test-Path -LiteralPath $dest) {
        Write-Host "repository already present: $dest (use 'deps sync' to update)"
    }
    else {
        $code = Invoke-Git @('clone', '--depth', '1', '--', $Url, $dest)
        if ($code -ne 0) {
            Write-Host 'ERROR: git clone failed'
            return 1
        }
        Write-Host "cloned: $Url -> $dest"
    }

    $urls = @(Get-DepUrls $Root)
    if ($urls -notcontains $Url) {
        $urls += $Url
        Set-DepUrls -Root $Root -Urls $urls
    }

    Link-DependencyMods $Root
    Report-MissingDeps $Root
    return 0
}

function Invoke-DepsSync([string]$Root) {
    if (-not (Test-Path -LiteralPath $Root -PathType Container)) {
        Write-Host "ERROR: workspace root does not exist: $Root"
        return 2
    }
    $urls = @(Get-DepUrls $Root)
    if ($urls.Count -eq 0) {
        Write-Host "no dependency repositories listed in .brotato.json; add one with: deps add <url>"
        return 0
    }
    New-Item -ItemType Directory -Force -Path (Join-Path $Root $DirDeps) | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $Root $DirMods) | Out-Null

    foreach ($url in $urls) {
        $dest = Join-Path (Join-Path $Root $DirDeps) (Get-RepoSlug $url)
        if (Test-Path -LiteralPath (Join-Path $dest '.git')) {
            $code = Invoke-Git @('-C', $dest, 'pull', '--ff-only')
            if ($code -ne 0) { Write-Host "warn: could not update $url" }
            else { Write-Host "updated: $url" }
        }
        elseif (Test-Path -LiteralPath $dest) {
            Write-Host "warn: $dest exists but is not a git clone; skipped"
        }
        else {
            $code = Invoke-Git @('clone', '--depth', '1', '--', $url, $dest)
            if ($code -ne 0) { Write-Host "ERROR: git clone failed for $url" }
            else { Write-Host "cloned: $url -> $dest" }
        }
    }

    Link-DependencyMods $Root
    Report-MissingDeps $Root
    return 0
}

function Invoke-DepsList([string]$Root) {
    $urls = @(Get-DepUrls $Root)
    if ($urls.Count -eq 0) { Write-Host 'no dependency repositories listed in .brotato.json' }
    foreach ($url in $urls) {
        $dest = Join-Path (Join-Path $Root $DirDeps) (Get-RepoSlug $url)
        $state = if (Test-Path -LiteralPath $dest) { 'cloned' } else { 'not cloned' }
        Write-Host "  $url  [$state]"
    }
    $modsDir = Join-Path $Root $DirMods
    if (Test-Path -LiteralPath $modsDir -PathType Container) {
        foreach ($p in @(Get-ChildItem -LiteralPath $modsDir -Directory)) {
            if (Test-IsLink $p.FullName) { Write-Host "  link: $($p.FullName)" }
        }
    }
    return 0
}

function Invoke-ModsList([string]$Root) {
    $modsDir = Join-Path $Root $DirMods
    if (-not (Test-Path -LiteralPath $modsDir -PathType Container)) {
        Write-Host "ERROR: mods-unpacked/ is missing: $modsDir"
        return 2
    }
    $present = @{}
    foreach ($dir in @(Get-ChildItem -LiteralPath $modsDir -Directory -Force -ErrorAction SilentlyContinue)) {
        $present[$dir.Name] = $true
    }
    $own = @(Get-ChildItem -LiteralPath $modsDir -Directory -Force -ErrorAction SilentlyContinue |
        Where-Object {
            -not $_.Name.StartsWith('.') -and
            -not (Test-IsLink $_.FullName) -and
            (Test-Path -LiteralPath (Join-Path $_.FullName 'manifest.json') -PathType Leaf)
        } |
        Sort-Object Name)
    if ($own.Count -eq 0) {
        Write-Host "no own mods found under $modsDir"
        return 0
    }
    Write-Host "Workspace: $Root"
    Write-Host "Own mods ($($own.Count)):"
    foreach ($entry in $own) {
        $data = $null
        try {
            $data = Get-Content -LiteralPath (Join-Path $entry.FullName 'manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json
        }
        catch {
            Write-Host "  $($entry.Name)  ERROR: $($_.Exception.Message)"
            continue
        }
        if ($null -eq $data) {
            Write-Host "  $($entry.Name)  ERROR: manifest.json is empty"
            continue
        }
        $version = '?'
        if ($data.PSObject.Properties['version_number'] -and $data.version_number -is [string]) { $version = $data.version_number }
        $required = @()
        if ($data.PSObject.Properties['dependencies'] -and $null -ne $data.dependencies) {
            $required = @($data.dependencies | Where-Object { $_ -is [string] })
        }
        $optional = @()
        if ($data.PSObject.Properties['optional_dependencies'] -and $null -ne $data.optional_dependencies) {
            $optional = @($data.optional_dependencies | Where-Object { $_ -is [string] })
        }
        $missing = @($required | Where-Object { -not $present.ContainsKey($_) })
        $depsText = if ($required.Count -gt 0) { $required -join ', ' } else { 'none' }
        $line = "  $($entry.Name)  $version  deps: $depsText"
        if ($optional.Count -gt 0) { $line += '  optional: ' + ($optional -join ', ') }
        $recipe = if (Test-Path -LiteralPath (Join-Path $entry.FullName $PlaytestRecipe) -PathType Leaf) { 'yes' } else { 'no' }
        $line += "  recipe: $recipe"
        if ($missing.Count -gt 0) { $line += '  MISSING: ' + ($missing -join ', ') }
        Write-Host $line
        $manifestId = "$($data.namespace)-$($data.name)"
        if ($data.PSObject.Properties['namespace'] -and $data.PSObject.Properties['name'] -and
            $data.namespace -is [string] -and $data.name -is [string] -and
            $data.namespace -ne '' -and $data.name -ne '' -and $manifestId -ne $entry.Name) {
            Write-Host "      warn: manifest id is $manifestId, folder is $($entry.Name)"
        }
    }
    return 0
}

function Invoke-ModsNew([string]$Root, [string]$Namespace, [string]$Name) {
    if (-not (Test-Path -LiteralPath $Root -PathType Container)) {
        Write-Host "ERROR: workspace root does not exist: $Root"
        return 2
    }
    if (-not (Test-Path -LiteralPath (Join-Path $Root $MarkerName) -PathType Leaf)) {
        Write-Host 'ERROR: .brotato.json not found; run init first'
        return 1
    }
    $modsDir = Join-Path $Root $DirMods
    if (-not (Test-Path -LiteralPath $modsDir -PathType Container)) {
        Write-Host 'ERROR: mods-unpacked/ is missing; run init first'
        return 1
    }
    if ($Namespace -notmatch '^[A-Za-z0-9_]{3,}$' -or $Name -notmatch '^[A-Za-z0-9_]{3,}$') {
        Write-Host 'ERROR: namespace and name must match ^[A-Za-z0-9_]{3,}$'
        return 1
    }
    $modId = "$Namespace-$Name"
    $folder = Join-Path $modsDir $modId
    if ((Test-Path -LiteralPath $folder) -or (Test-IsLink $folder)) {
        Write-Host "ERROR: mod folder already exists: $folder"
        return 1
    }
    $docsDir = Join-Path (Join-Path (Join-Path $Root 'docs') 'mods') $modId
    try {
        $manifestJson = @(
            '{',
            "  `"name`": `"$Name`",",
            "  `"namespace`": `"$Namespace`",",
            '  "version_number": "0.1.0",',
            '  "website_url": "",',
            '  "description": "TODO: describe this mod.",',
            '  "dependencies": [],',
            '  "extra": {',
            '    "godot": {',
            '      "authors": [',
            '        "TODO"',
            '      ],',
            "      `"compatible_mod_loader_version`": [`"$DefaultModLoaderVersion`"],",
            "      `"compatible_game_version`": [`"$DefaultGameVersion`"]",
            '    }',
            '  }',
            '}'
        ) -join "`n"
        $modMain = @(
            'extends Node',
            '',
            "const MOD_ID := `"$modId`"",
            "const LOG_NAME := `"${Name}:Main`"",
            '',
            '',
            'func _init() -> void:',
            '    # Install script extensions here only; content registration belongs after',
            '    # autoloads exist (_ready() + call_deferred).',
            '    ModLoaderLog.info("Loaded " + MOD_ID, LOG_NAME)',
            ''
        ) -join "`n"
        $playtestJson = @(
            '{',
            '  "character": "character_well_rounded",',
            '  "items": [],',
            '  "weapons": [],',
            '  "seconds": 12',
            '}'
        ) -join "`n"
        $publishJson = @(
            '{',
            '  "workshop_id": "",',
            '  "preview": "",',
            '  "visibility": "",',
            '  "tags": [],',
            '  "last_published_version": "",',
            '  "last_published_at": "",',
            '  "last_published_zip": ""',
            '}'
        ) -join "`n"

        New-Item -ItemType Directory -Force -Path $folder | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $folder 'manifest.json'), ($manifestJson + "`n"), $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $folder 'mod_main.gd'), $modMain, $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $folder $PlaytestRecipe), ($playtestJson + "`n"), $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $folder $PublishMetadata), ($publishJson + "`n"), $Utf8NoBom)
        New-Item -ItemType Directory -Force -Path $docsDir | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $docsDir 'CHANGELOG.md'), "# $modId changelog`n`n## Unreleased`n", $Utf8NoBom)
    }
    catch {
        Write-Host "ERROR: could not create mod files: $($_.Exception.Message)"
        return 2
    }
    Write-Host "created mod: $folder"
    Write-Host "created recipe: $(Join-Path $folder $PlaytestRecipe)"
    Write-Host "created publish metadata: $(Join-Path $folder $PublishMetadata)"
    Write-Host "created changelog: $(Join-Path $docsDir 'CHANGELOG.md')"
    Write-Host 'next: edit manifest.json (authors/description), implement mod_main.gd, then validate/build/test'
    return 0
}

function Invoke-Check([string]$Root) {
    $failures = @()
    $dirs = [ordered]@{
        game = $DirGame
        tools = $DirTools
        mods = $DirMods
        import = $DirImport
        dist = $DirDist
        deps = $DirDeps
    }
    foreach ($key in $dirs.Keys) {
        $p = Join-Path $Root $dirs[$key]
        if (Test-Path -LiteralPath $p -PathType Container) { $status = 'ok' } else { $status = 'MISSING'; $failures += $dirs[$key] }
        Write-Host ("  {0,-6} {1,-15} {2}" -f $key, $dirs[$key], $status)
    }

    $marker = Join-Path $Root $MarkerName
    if (Test-Path -LiteralPath $marker -PathType Leaf) {
        Write-Host ("  marker {0,-15} {1}" -f $MarkerName, 'ok')
    }
    else {
        Write-Host ("  marker {0,-15} {1}" -f $MarkerName, 'MISSING')
        $failures += $MarkerName
    }

    $link = Join-Path (Join-Path $Root $DirGame) 'mods-unpacked'
    if (Test-Path -LiteralPath $link) {
        $kind = if (Test-IsLink $link) { 'link' } else { 'directory' }
        Write-Host "  editor mods (.game/mods-unpacked) ok ($kind)"
    }
    else {
        Write-Host '  editor mods (.game/mods-unpacked) MISSING - run link or sync'
        $failures += '.game/mods-unpacked'
    }

    $game = Join-Path $Root $DirGame
    if (Test-Path -LiteralPath $game -PathType Container) {
        if (-not (Test-Path -LiteralPath (Join-Path $game 'project.godot') -PathType Leaf)) {
            Write-Host '  warn: .game/project.godot not found (recover the project first)'
        }
        if (-not (Test-Path -LiteralPath (Join-Path $game 'steam_data.json') -PathType Leaf)) {
            Write-Host '  warn: .game/steam_data.json not found'
        }
    }

    $gi = Join-Path $Root '.gitignore'
    if (Test-Path -LiteralPath $gi -PathType Leaf) {
        $lines = @(Get-Content -LiteralPath $gi -Encoding UTF8)
        $absent = @($GitignoreLines | Where-Object { $lines -notcontains $_ })
        if ($absent.Count -gt 0) {
            Write-Host ("  warn: .gitignore is missing: " + ($absent -join ', '))
        }
    }
    else {
        Write-Host '  warn: .gitignore is missing'
    }

    if ($failures.Count -gt 0) {
        Write-Host ("`nFAIL - missing: " + ($failures -join ', '))
        return 1
    }
    Write-Host "`nOK - standard workspace layout"
    return 0
}

function Invoke-Init([string]$Root, [bool]$Link) {
    Write-Host "Workspace: $Root"
    New-Item -ItemType Directory -Force -Path $Root | Out-Null
    foreach ($d in @($DirGame, $DirTools, $DirMods, $DirImport, $DirDist, $DirDeps)) {
        New-Item -ItemType Directory -Force -Path (Join-Path $Root $d) | Out-Null
    }
    Write-Host 'dirs: ok'
    Write-Host ("marker: " + (Write-Marker $Root))
    $added = @(Update-Gitignore $Root)
    if ($added.Count -eq 0) {
        Write-Host 'gitignore: already covers the generated folders'
    }
    else {
        Write-Host ("gitignore: added " + ($added -join ', '))
    }
    if ($Link) {
        Write-Host ("editor link: " + (New-EditorLink $Root))
    }
    else {
        Write-Host 'editor link: skipped (-NoLink); run sync after each change'
    }
    Write-Host 'next: recover the game into .game/ (brotato-mod-setup) and create mods under mods-unpacked/'
}

if ([string]::IsNullOrWhiteSpace($Command)) {
    Write-Host 'Usage: workspace.ps1 init|link|sync|check|stage-imports|deps|mods ... [workspace-root] [-NoLink]'
    exit 2
}

if ($Command.ToLower() -eq 'mods') {
    $action = if ($null -ne $Root) { $Root.ToLower() } else { '' }
    $extra = @()
    if ($null -ne $Rest) { $extra = @($Rest) }
    switch ($action) {
        'list' {
            $ws = if ($extra.Count -ge 1) { $extra[0] } else { (Get-Location).Path }
            if (-not (Test-Path -LiteralPath $ws)) { Write-Host "ERROR: workspace root does not exist: $ws"; exit 2 }
            $ws = (Resolve-Path -LiteralPath $ws).Path
            exit (Invoke-ModsList -Root $ws)
        }
        'new' {
            if ($extra.Count -lt 2) {
                Write-Host 'ERROR: mods new needs <Namespace> <Name> [workspace-root]'
                exit 2
            }
            if ($extra.Count -gt 3) {
                Write-Host 'ERROR: too many arguments for mods new'
                exit 2
            }
            $namespace = $extra[0]
            $name = $extra[1]
            $ws = if ($extra.Count -ge 3) { $extra[2] } else { (Get-Location).Path }
            if (-not (Test-Path -LiteralPath $ws)) { Write-Host "ERROR: workspace root does not exist: $ws"; exit 2 }
            $ws = (Resolve-Path -LiteralPath $ws).Path
            exit (Invoke-ModsNew -Root $ws -Namespace $namespace -Name $name)
        }
        default {
            Write-Host 'ERROR: mods needs an action: list | new'
            exit 2
        }
    }
}

if ($Command.ToLower() -eq 'deps') {
    $action = if ($null -ne $Root) { $Root.ToLower() } else { '' }
    $extra = @()
    if ($null -ne $Rest) { $extra = @($Rest) }
    switch ($action) {
        'add' {
            if ($extra.Count -lt 1) {
                Write-Host 'ERROR: deps add needs a git repository URL'
                exit 2
            }
            $url = $extra[0]
            $ws = if ($extra.Count -ge 2) { $extra[1] } else { (Get-Location).Path }
            if (-not (Test-Path -LiteralPath $ws)) { Write-Host "ERROR: workspace root does not exist: $ws"; exit 2 }
            $ws = (Resolve-Path -LiteralPath $ws).Path
            exit (Invoke-DepsAdd -Root $ws -Url $url)
        }
        'sync' {
            $ws = if ($extra.Count -ge 1) { $extra[0] } else { (Get-Location).Path }
            if (-not (Test-Path -LiteralPath $ws)) { Write-Host "ERROR: workspace root does not exist: $ws"; exit 2 }
            $ws = (Resolve-Path -LiteralPath $ws).Path
            exit (Invoke-DepsSync -Root $ws)
        }
        'link' {
            $ws = if ($extra.Count -ge 1) { $extra[0] } else { (Get-Location).Path }
            if (-not (Test-Path -LiteralPath $ws)) { Write-Host "ERROR: workspace root does not exist: $ws"; exit 2 }
            $ws = (Resolve-Path -LiteralPath $ws).Path
            Link-DependencyMods $ws
            Report-MissingDeps $ws
            exit 0
        }
        'list' {
            $ws = if ($extra.Count -ge 1) { $extra[0] } else { (Get-Location).Path }
            if (-not (Test-Path -LiteralPath $ws)) { Write-Host "ERROR: workspace root does not exist: $ws"; exit 2 }
            $ws = (Resolve-Path -LiteralPath $ws).Path
            exit (Invoke-DepsList -Root $ws)
        }
        default {
            Write-Host 'ERROR: deps needs an action: add | sync | link | list'
            exit 2
        }
    }
}

if ([string]::IsNullOrWhiteSpace($Root)) { $Root = (Get-Location).Path }
if (-not (Test-Path -LiteralPath $Root)) {
    if ($Command -eq 'init') {
        New-Item -ItemType Directory -Force -Path $Root | Out-Null
    }
    else {
        Write-Host "ERROR: workspace root does not exist: $Root"
        exit 2
    }
}
$Root = (Resolve-Path -LiteralPath $Root).Path

switch ($Command.ToLower()) {
    'init' {
        Invoke-Init -Root $Root -Link (-not $NoLink)
        exit 0
    }
    'link' {
        if (-not (Test-Path -LiteralPath (Join-Path $Root $DirGame) -PathType Container)) {
            Write-Host 'ERROR: .game/ is missing; create the layout first with: init'
            exit 1
        }
        Write-Host ("editor link: " + (New-EditorLink $Root))
        exit 0
    }
    'sync' {
        Write-Host ("editor sync: " + (Sync-Mods $Root))
        exit 0
    }
    'check' {
        exit (Invoke-Check -Root $Root)
    }
    'stage-imports' {
        Stage-Imports -Root $Root
        exit 0
    }
    default {
        Write-Host "Unknown command: $Command"
        exit 2
    }
}
