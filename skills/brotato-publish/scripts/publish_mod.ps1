# Prepare and publish a built Brotato mod to the Steam Workshop.
#
# Usage:
#   publish_mod.ps1 <mod-folder> [-Workspace ROOT] [-Zip ZIP]
#                  [-Preview IMAGE] [-Visibility public|friends|private|unlisted]
#                  [-Tags CSV] [-WorkshopId ID] [-New] [-Upload]
#                  [-WorkshopPage] [-Record ID] [-Godot PATH] [-Timeout SECONDS]
#
# Modes:
#   (default)       validate and print the planned upload (no side effects)
#   -Upload         upload/update through a command-line GodotSteam uploader
#   -WorkshopPage   scaffold docs/mods/<ModId>/WORKSHOP.md and exit
#   -Record ID      record an item id after an upload done elsewhere
#
# Bookkeeping is stored in <mod-folder>/.brotato-publish.json. The helper uses
# the same Steam Workshop APIs as GodotWorkshopUtility.exe, but runs headless
# through the pinned GodotSteam executable. Steam must be running and logged in.
# Existing Workshop titles are preserved; the mod id is used only for new items
# or an empty title.
# Exit codes: 0 success, 1 validation/publish failure, 2 usage/IO error.
# Windows PowerShell 5.1 compatible.

[CmdletBinding()]
param(
    [Parameter(Position = 0)][string]$ModFolder = '',
    [string]$Workspace = '',
    [string]$Zip = '',
    [string]$Preview = '',
    [string]$Visibility = '',
    [string]$Tags = '',
    [string]$WorkshopId = '',
    [switch]$New,
    [switch]$Upload,
    [Alias('Page')][switch]$WorkshopPage,
    [string]$Record = '',
    [string]$Godot = '',
    [int]$Timeout = 120
)

$ErrorActionPreference = 'Stop'
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$AppId = 1942280
$MetadataFile = '.brotato-publish.json'
$VisibilityMap = @{ 'public' = 0; 'friends' = 1; 'private' = 2; 'unlisted' = 3 }
$KnownOrder = @('workshop_id', 'preview', 'visibility', 'tags', 'last_published_version', 'last_published_at', 'last_published_zip')

$PreviewGiven = $PSBoundParameters.ContainsKey('Preview')
$VisibilityGiven = $PSBoundParameters.ContainsKey('Visibility')
$TagsGiven = $PSBoundParameters.ContainsKey('Tags')
$WorkshopIdGiven = $PSBoundParameters.ContainsKey('WorkshopId')
$RecordGiven = $PSBoundParameters.ContainsKey('Record')

if ($ModFolder -eq '') {
    Write-Host 'Usage: publish_mod.ps1 <mod-folder> [-Workspace ROOT] [-Zip ZIP] [-Preview IMAGE]'
    Write-Host '                            [-Visibility public|friends|private|unlisted] [-Tags CSV]'
    Write-Host '                            [-WorkshopId ID] [-New] [-Upload] [-Record ID] [-Godot PATH]'
    exit 2
}

function Resolve-PathOrNull([string]$Path) {
    if ([string]::IsNullOrWhiteSpace($Path)) { return $null }
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    return (Resolve-Path -LiteralPath $Path).Path
}

function Find-WorkspaceRoot([string]$ModDir, [string]$Override) {
    if ($Override -ne '') {
        $resolved = Resolve-PathOrNull $Override
        if ($null -eq $resolved) { throw "workspace root does not exist: $Override" }
        return $resolved
    }
    $candidate = $ModDir
    for ($i = 0; $i -lt 4; $i++) {
        $candidate = Split-Path -Parent $candidate
        if ([string]::IsNullOrWhiteSpace($candidate)) { break }
        if (Test-Path -LiteralPath (Join-Path $candidate '.brotato.json') -PathType Leaf) {
            return $candidate
        }
    }
    $parent = Split-Path -Parent $ModDir
    if ((Split-Path -Leaf $parent) -eq 'mods-unpacked') {
        return (Split-Path -Parent $parent)
    }
    return $parent
}

function Normalize-Id([string]$Value) {
    $text = $Value.Trim()
    if ($text -notmatch '^[0-9]+$') { return '' }
    $parsed = [uint64]0
    if (-not [uint64]::TryParse($text, [ref]$parsed) -or $parsed -eq 0) { return '' }
    return $parsed.ToString()
}

function Split-Tags([string]$Value) {
    $out = @()
    foreach ($part in ($Value -split ',')) {
        $trimmed = $part.Trim()
        if ($trimmed -ne '') { $out += $trimmed }
    }
    return $out
}

function Resolve-PreviewPath([string]$WorkspaceRoot, [string]$Value) {
    if ([string]::IsNullOrWhiteSpace($Value)) { return $null }
    $path = $Value
    if (-not [System.IO.Path]::IsPathRooted($path)) {
        $path = Join-Path $WorkspaceRoot $path
    }
    $path = [System.IO.Path]::GetFullPath($path)
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "preview image not found: $path"
    }
    $item = Get-Item -LiteralPath $path
    $ext = $item.Extension.ToLowerInvariant()
    if (@('.png', '.jpg', '.jpeg') -notcontains $ext) {
        throw "preview image must be .png, .jpg or .jpeg: $path"
    }
    if ($item.Length -le 0) { throw "preview image is empty: $path" }
    if ($item.Length -gt 1000000) { throw "preview image is larger than 1 MB: $path" }
    return $path
}

function Find-GodotSteam([string]$WorkspaceRoot, [string]$Override) {
    if ($Override -ne '') {
        $path = Resolve-PathOrNull $Override
        if ($null -eq $path -or -not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
        return $path
    }
    $tools = Join-Path $WorkspaceRoot '.tools\godotsteam'
    if (-not (Test-Path -LiteralPath $tools -PathType Container)) { return $null }
    foreach ($pattern in @('*editor*.exe', '*editor*')) {
        $candidate = Get-ChildItem -LiteralPath $tools -Recurse -File -Filter $pattern -ErrorAction SilentlyContinue |
            Sort-Object FullName | Select-Object -First 1
        if ($null -ne $candidate) { return $candidate.FullName }
    }
    return $null
}

function Get-MetaProperty([object]$Meta, [string]$Name) {
    if ($null -eq $Meta) { return $null }
    return $Meta.PSObject.Properties[$Name]
}

function Get-MetaString([object]$Meta, [string]$Name) {
    $prop = Get-MetaProperty $Meta $Name
    if ($null -eq $prop) { return '' }
    if ($null -eq $prop.Value) { return '' }
    if ($prop.Value -isnot [string]) { throw "metadata $Name must be a string" }
    return $prop.Value
}

function Get-MetaTags([object]$Meta) {
    $prop = Get-MetaProperty $Meta 'tags'
    $list = New-Object System.Collections.Generic.List[string]
    if ($null -eq $prop) { return $list }
    if ($null -eq $prop.Value) { return $list }
    if ($prop.Value -isnot [System.Array]) { throw 'metadata tags must be an array of strings' }
    foreach ($item in $prop.Value) {
        if ($item -isnot [string]) { throw 'metadata tags must be an array of strings' }
        $trimmed = $item.Trim()
        if ($trimmed -ne '') { $list.Add($trimmed) }
    }
    return $list
}

function Set-MetaValue([object]$Meta, [string]$Name, $Value) {
    if ($null -ne $Meta.PSObject.Properties[$Name]) {
        $Meta.PSObject.Properties[$Name].Value = $Value
    }
    else {
        $Meta | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force
    }
}

function Write-Metadata([string]$Path, [object]$Meta) {
    $ordered = [ordered]@{}
    foreach ($key in $KnownOrder) {
        $prop = Get-MetaProperty $Meta $key
        if ($null -ne $prop) {
            $ordered[$key] = $prop.Value
        }
        elseif ($key -eq 'tags') {
            $ordered[$key] = @()
        }
        else {
            $ordered[$key] = ''
        }
    }
    foreach ($prop in $Meta.PSObject.Properties) {
        if (-not $ordered.Contains($prop.Name)) { $ordered[$prop.Name] = $prop.Value }
    }
    $json = ($ordered | ConvertTo-Json -Depth 10) -replace "`r`n", "`n"
    [System.IO.File]::WriteAllText($Path, ($json + "`n"), $Utf8NoBom)
}

function Write-MetadataOrExit([string]$Path, [object]$Meta) {
    try {
        Write-Metadata $Path $Meta
    }
    catch {
        Write-Host "ERROR: cannot write ${Path}: $($_.Exception.Message)"
        exit 2
    }
}

function Get-WorkshopPageText([object]$Manifest, [string]$ModId, [string]$Version, [object]$Metadata) {
    $dependencies = @()
    $optionalDependencies = @()
    if ($null -ne $Manifest.PSObject.Properties['dependencies'] -and $null -ne $Manifest.dependencies) {
        $dependencies = @($Manifest.dependencies | Where-Object { $_ -is [string] -and $_.Trim() -ne '' })
    }
    if ($null -ne $Manifest.PSObject.Properties['optional_dependencies'] -and $null -ne $Manifest.optional_dependencies) {
        $optionalDependencies = @($Manifest.optional_dependencies | Where-Object { $_ -is [string] -and $_.Trim() -ne '' })
    }
    $workshopId = [string](Get-MetaString $Metadata 'workshop_id')
    $previewValue = [string](Get-MetaString $Metadata 'preview')
    $visibilityValue = [string](Get-MetaString $Metadata 'visibility')
    $tagList = @()
    try { $tagList = @(Get-MetaTags $Metadata | ForEach-Object { $_ }) } catch { $tagList = @() }
    $description = ''
    if ($null -ne $Manifest.PSObject.Properties['description'] -and $null -ne $Manifest.description) {
        $description = [string]$Manifest.description
    }
    $dependencyText = if ($dependencies.Count -gt 0) { $dependencies -join ', ' } else { '(none)' }
    $optionalText = if ($optionalDependencies.Count -gt 0) { $optionalDependencies -join ', ' } else { '(none)' }
    $tagText = if ($tagList.Count -gt 0) { $tagList -join ', ' } else { '(none)' }
    $lines = @(
        "# Workshop page - $ModId",
        '',
        'This file is a local copy/checklist for the Steam Workshop page. publish_mod does not',
        'parse or upload it. Use it to keep the page description, change notes, and dependency',
        'list ready while the helper uploads the zip, preview, tags, visibility, and title.',
        '',
        '## Helper-managed fields',
        '',
        "- Workshop item: $(if ($workshopId -ne '') { $workshopId } else { '(not set)' })",
        "- Preview: $(if ($previewValue -ne '') { $previewValue } else { '(none)' })",
        "- Visibility: $(if ($visibilityValue -ne '') { $visibilityValue } else { '(leave unchanged)' })",
        "- Tags: $tagText",
        "- Manifest version: $Version",
        '',
        'The title is set to the mod id only when creating an item or when the Workshop title',
        'is empty. If a title already exists on the Workshop page, uploads retain it.',
        '',
        '## Manual page fields',
        '',
        '### Title',
        '',
        "Suggested title / mod id: ``$ModId``",
        '',
        'If you set a custom title on the Steam Workshop page, the helper preserves it.',
        '',
        '### Description',
        '',
        "Manifest description: $(if ($description -ne '') { $description } else { '(empty)' })",
        '',
        '<!-- Paste or write the Workshop page description here. -->',
        '',
        '### Required dependencies',
        '',
        "Declared in manifest.json: $dependencyText",
        "Optional dependencies: $optionalText",
        '',
        'Dependencies are not bundled in the zip; list/subscribe them on the Steam Workshop page.',
        '',
        '### Change notes',
        '',
        '<!-- Paste the change notes for the next published update here. -->',
        '',
        '### Screenshots and additional images',
        '',
        '<!-- Add screenshots or extra images on the Workshop page. -->',
        '',
        '## Upload checklist',
        '',
        '- [ ] Description matches this copy',
        '- [ ] Change notes written',
        '- [ ] Required dependencies listed on the Workshop page',
        '- [ ] Preview, tags, and visibility set in `.brotato-publish.json`',
        '- [ ] Title checked; leave it blank/unchanged to let the helper use the mod id',
        ''
    )
    return ($lines -join "`n")
}

function Stage-Uploader([string]$WorkspaceRoot, [string]$SkillRoot) {
    $source = Join-Path (Join-Path (Join-Path $SkillRoot 'references') 'examples') 'workshop_uploader'
    if (-not (Test-Path -LiteralPath (Join-Path $source 'project.godot') -PathType Leaf) -or
        -not (Test-Path -LiteralPath (Join-Path $source 'uploader.gd') -PathType Leaf)) {
        throw "uploader example project not found under $source"
    }
    $stage = Join-Path (Join-Path $WorkspaceRoot '.tools') 'publish-uploader'
    if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $stage | Out-Null
    Copy-Item -Path (Join-Path $source '*') -Destination $stage -Recurse -Force
    return $stage
}

function Invoke-Uploader([string]$GodotPath, [string]$Stage, [object]$Config, [int]$TimeoutSeconds) {
    $configPath = Join-Path $Stage 'config.json'
    $resultPath = Join-Path $Stage 'result.json'
    $configJson = ($Config | ConvertTo-Json -Depth 8) -replace "`r`n", "`n"
    [System.IO.File]::WriteAllText($configPath, ($configJson + "`n"), $Utf8NoBom)
    if (Test-Path -LiteralPath $resultPath) { Remove-Item -LiteralPath $resultPath -Force }
    $stdout = Join-Path $Stage 'uploader.stdout.txt'
    $stderr = Join-Path $Stage 'uploader.stderr.txt'
    $oldConfig = $env:BROTATO_PUBLISH_CONFIG
    $process = $null
    try {
        $env:BROTATO_PUBLISH_CONFIG = $configPath
        $process = Start-Process -FilePath $GodotPath -ArgumentList @('--path', $Stage, '--no-window') `
            -WorkingDirectory $Stage -PassThru -NoNewWindow `
            -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    }
    catch {
        return @{ Result = $null; Error = "cannot start uploader: $($_.Exception.Message)" }
    }
    finally {
        $env:BROTATO_PUBLISH_CONFIG = $oldConfig
    }
    $timedOut = $false
    if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
        $timedOut = $true
        try { $process.Kill() } catch { }
        try { $process.WaitForExit() } catch { }
    }
    if (-not (Test-Path -LiteralPath $resultPath -PathType Leaf)) {
        $detail = ''
        if (Test-Path -LiteralPath $stdout) { $detail += (Get-Content -LiteralPath $stdout -Raw -ErrorAction SilentlyContinue) }
        if (Test-Path -LiteralPath $stderr) { $detail += "`n" + (Get-Content -LiteralPath $stderr -Raw -ErrorAction SilentlyContinue) }
        $tail = @(($detail -split "`n") | Select-Object -Last 20) -join "`n"
        $reason = if ($timedOut) { "uploader timed out after $TimeoutSeconds seconds" } else { "uploader wrote no result" }
        return @{ Result = $null; Error = ($reason + $(if ($tail.Trim() -ne '') { "`n" + $tail } else { '' })) }
    }
    try {
        $result = Get-Content -LiteralPath $resultPath -Raw -Encoding UTF8 | ConvertFrom-Json
    }
    catch {
        return @{ Result = $null; Error = "cannot read uploader result: $($_.Exception.Message)" }
    }
    if ($null -eq $result) { return @{ Result = $null; Error = 'uploader result is not a JSON object' } }
    return @{ Result = $result; Error = $null }
}

try {
    if ($Timeout -lt 1) {
        Write-Host 'ERROR: -Timeout must be at least 1'
        exit 2
    }
    if ($Workspace -ne '' -and -not (Test-Path -LiteralPath $Workspace -PathType Container)) {
        Write-Host "ERROR: workspace root does not exist: $Workspace"
        exit 2
    }
    $target = Resolve-PathOrNull $ModFolder
    if ($null -eq $target) {
        Write-Host "ERROR: not a directory: $ModFolder"
        exit 2
    }
    if ((Test-Path -LiteralPath $target -PathType Leaf) -and (Split-Path -Leaf $target) -eq 'manifest.json') {
        $modDir = Split-Path -Parent $target
    }
    else {
        $modDir = $target
        if (-not (Test-Path -LiteralPath $modDir -PathType Container)) {
            Write-Host "ERROR: not a directory: $ModFolder"
            exit 2
        }
    }
    if (-not (Test-Path -LiteralPath (Join-Path $modDir 'manifest.json') -PathType Leaf)) {
        throw "manifest.json not found in $modDir"
    }
    $manifest = Get-Content -LiteralPath (Join-Path $modDir 'manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($manifest.namespace -isnot [string] -or $manifest.name -isnot [string] -or $manifest.version_number -isnot [string]) {
        throw 'manifest namespace, name and version_number must be strings'
    }
    $modId = "$($manifest.namespace)-$($manifest.name)"
    if ((Split-Path -Leaf $modDir) -ne $modId) {
        throw "mod folder name ($(Split-Path -Leaf $modDir)) must equal manifest id ($modId)"
    }
    $version = $manifest.version_number
    $workspaceRoot = Find-WorkspaceRoot $modDir $Workspace
    $metadataPath = Join-Path $modDir $MetadataFile
    if (Test-Path -LiteralPath $metadataPath -PathType Leaf) {
        $meta = Get-Content -LiteralPath $metadataPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($null -eq $meta) { throw "$metadataPath must contain a JSON object" }
    }
    else {
        $meta = [pscustomobject]@{}
    }

    if ($WorkshopPage) {
        if ($Upload -or $RecordGiven -or $New -or $WorkshopIdGiven -or $PreviewGiven -or $VisibilityGiven -or $TagsGiven) {
            Write-Host 'ERROR: -WorkshopPage cannot be combined with upload/record/new/workshop-id/preview/visibility/tags'
            exit 2
        }
        $pagePath = Join-Path (Join-Path (Join-Path (Join-Path $workspaceRoot 'docs') 'mods') $modId) 'WORKSHOP.md'
        if (Test-Path -LiteralPath $pagePath -PathType Leaf) {
            Write-Host "workshop page exists: $pagePath; not overwritten"
            exit 0
        }
        try {
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $pagePath) | Out-Null
            [System.IO.File]::WriteAllText($pagePath, ((Get-WorkshopPageText $manifest $modId $version $meta) + "`n"), $Utf8NoBom)
        }
        catch {
            Write-Host "ERROR: cannot write ${pagePath}: $($_.Exception.Message)"
            exit 2
        }
        Write-Host "created workshop page: $pagePath"
        exit 0
    }

    if ($RecordGiven) {
        if ($Upload -or $New -or $WorkshopIdGiven -and $WorkshopId -ne '') {
            Write-Host 'ERROR: -Record cannot be combined with -Upload, -New, or -WorkshopId'
            exit 2
        }
        $recorded = Normalize-Id $Record
        if ($recorded -eq '') { throw '-Record needs a positive numeric Workshop item id' }
        if ($PreviewGiven) {
            $null = Resolve-PreviewPath $workspaceRoot $Preview
            Set-MetaValue $meta 'preview' $Preview.Trim()
        }
        if ($VisibilityGiven) {
            $vis = $Visibility.Trim().ToLowerInvariant()
            if ($vis -ne '' -and -not $VisibilityMap.ContainsKey($vis)) { throw 'visibility must be public, friends, private, or unlisted' }
            Set-MetaValue $meta 'visibility' $vis
        }
        if ($TagsGiven) { Set-MetaValue $meta 'tags' ([string[]](Split-Tags $Tags)) }
        Set-MetaValue $meta 'workshop_id' $recorded
        Write-MetadataOrExit $metadataPath $meta
        Write-Host "recorded workshop_id $recorded in $metadataPath"
        exit 0
    }

    if ($New -and $WorkshopIdGiven -and $WorkshopId -ne '') {
        Write-Host 'ERROR: -New and -WorkshopId are mutually exclusive'
        exit 2
    }

    $rawIdProp = Get-MetaProperty $meta 'workshop_id'
    $rawId = if ($null -ne $rawIdProp) { $rawIdProp.Value } else { '' }
    $currentId = ''
    if ($null -ne $rawId -and $rawId -ne '') {
        $currentId = Normalize-Id ([string]$rawId)
        if ($currentId -eq '') { throw "metadata workshop_id is not a positive numeric id: $rawId" }
    }

    if ($PreviewGiven) { $previewValue = $Preview } else { $previewValue = Get-MetaString $meta 'preview' }
    $previewPath = Resolve-PreviewPath $workspaceRoot $previewValue

    if ($VisibilityGiven) { $visibilityValue = $Visibility } else { $visibilityValue = Get-MetaString $meta 'visibility' }
    $visibilityValue = $visibilityValue.Trim().ToLowerInvariant()
    if ($visibilityValue -ne '' -and -not $VisibilityMap.ContainsKey($visibilityValue)) {
        throw "visibility must be public, friends, private, or unlisted: $visibilityValue"
    }

    if ($TagsGiven) {
        $tagsList = Split-Tags $Tags
    }
    else {
        $tagsList = Get-MetaTags $meta
    }
    $tagArray = [string[]]@($tagsList | ForEach-Object { $_ })

    if ($New) {
        if ($currentId -ne '') { throw "metadata already has workshop_id $currentId; remove it to create a new item" }
        $effectiveId = ''
    }
    else {
        $overrideId = if ($WorkshopIdGiven -and $WorkshopId -ne '') { Normalize-Id $WorkshopId } else { '' }
        if ($WorkshopIdGiven -and $WorkshopId -ne '' -and $overrideId -eq '') { throw '-WorkshopId needs a positive numeric id' }
        $effectiveId = if ($overrideId -ne '') { $overrideId } else { $currentId }
    }

    if ($Upload -and -not $New -and $effectiveId -eq '') {
        throw 'no workshop_id; use -New for a first upload or -Record after an upload elsewhere'
    }

    $zipValue = if ($Zip -ne '') { $Zip.Trim() } else { "dist/$modId.zip" }
    $zipPath = $zipValue
    if (-not [System.IO.Path]::IsPathRooted($zipPath)) { $zipPath = Join-Path $workspaceRoot $zipPath }
    $zipPath = [System.IO.Path]::GetFullPath($zipPath)
    if (-not (Test-Path -LiteralPath $zipPath -PathType Leaf)) {
        throw "built zip not found: $zipPath"
    }
    if ((Get-Item -LiteralPath $zipPath).Length -le 0) { throw "built zip is empty: $zipPath" }
    if ((Get-Item -LiteralPath $zipPath).Extension.ToLowerInvariant() -ne '.zip') { throw "upload content must be a .zip: $zipPath" }

    $godotPath = Find-GodotSteam $workspaceRoot $Godot
    if ($null -eq $godotPath) {
        Write-Host 'ERROR: GodotSteam editor not found; run the setup bootstrap or pass -Godot'
        exit 2
    }

    $skillRoot = Split-Path -Parent $PSScriptRoot
    try {
        $stage = Stage-Uploader $workspaceRoot $skillRoot
    }
    catch {
        Write-Host "ERROR: $($_.Exception.Message)"
        exit 2
    }

    Write-Host "mod: $modId ($version)"
    Write-Host "zip: $zipPath"
    if ($effectiveId -ne '') { Write-Host "workshop item: $effectiveId" }
    elseif ($New) { Write-Host 'workshop item: (new item)' }
    else { Write-Host 'workshop item: (not set; first upload needs -New)' }
    Write-Host ("preview: " + $(if ($null -ne $previewPath) { $previewPath } else { '(none)' }))
    Write-Host ("visibility: " + $(if ($visibilityValue -ne '') { $visibilityValue } else { '(leave unchanged)' }))
    Write-Host ("tags: " + $(if ($tagArray.Count -gt 0) { $tagArray -join ', ' } else { '(leave unchanged)' }))
    Write-Host "title: $modId (sets only a new/empty title; existing Workshop title retained)"
    Write-Host ("metadata: $metadataPath (" + $(if (Test-Path -LiteralPath $metadataPath -PathType Leaf) { 'present' } else { 'will be created on success' }) + ')')
    Write-Host "tool: $godotPath"
    if (-not $Upload) {
        Write-Host 'prepare only - add -Upload to publish'
        exit 0
    }

    $config = [ordered]@{
        action = 'upload'
        app_id = $AppId
        new_item = [bool]$New
        workshop_id = $effectiveId
        content_folder = $zipPath
        title = $modId
        result_path = (Join-Path $stage 'result.json')
    }
    if ($null -ne $previewPath) { $config['preview'] = $previewPath }
    if ($visibilityValue -ne '') { $config['visibility'] = $VisibilityMap[$visibilityValue] }
    if ($tagArray.Count -gt 0) { $config['tags'] = $tagArray }

    $outcome = Invoke-Uploader $godotPath $stage $config $Timeout
    if ($null -ne $outcome.Error) { throw $outcome.Error }
    $result = $outcome.Result
    Write-Host ("steam result: ok=$($result.ok) result=$($result.result) message=$($result.message)")
    if ($result.title_preserved -eq $true) { Write-Host 'title: existing Workshop title retained' }
    if ($result.needs_tos -eq $true) { Write-Host 'Steam requires the Workshop legal agreement. Accept it in Steam, then rerun.' }
    $resultId = Normalize-Id ([string]$result.workshop_id)
    if ($resultId -ne '') { Write-Host "workshop_id: $resultId" }

    if ($resultId -ne '') { Set-MetaValue $meta 'workshop_id' $resultId }
    if ($PreviewGiven) { Set-MetaValue $meta 'preview' $Preview.Trim() }
    if ($VisibilityGiven) { Set-MetaValue $meta 'visibility' $visibilityValue }
    if ($TagsGiven) { Set-MetaValue $meta 'tags' $tagArray }
    if ($result.ok -eq $true) {
        Set-MetaValue $meta 'last_published_version' $version
        Set-MetaValue $meta 'last_published_at' ([DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ'))
        Set-MetaValue $meta 'last_published_zip' $zipValue
    }
    if ($result.ok -eq $true -or $resultId -ne '') { Write-MetadataOrExit $metadataPath $meta }
    if ($result.ok -eq $true) {
        Write-Host "published $modId $version"
        exit 0
    }
    if ($resultId -ne '') { Write-Host 'publish failed; the new item id was recorded' }
    else { Write-Host 'publish failed; no item id was recorded' }
    exit 1
}
catch {
    Write-Host "ERROR: $($_.Exception.Message)"
    exit 1
}
