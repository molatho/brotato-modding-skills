# Manual fallback — workspace scripts

The files in this directory (`workspace.py`, `workspace.ps1`, `workspace.sh`) are conveniences. If
you or the user do not want to execute code from this repository, perform the equivalent steps
below by hand. Run commands from the workspace root and use the Windows or POSIX form for your
host. `init`, `link`, `sync`, `check`, `stage-imports`, `deps ...`, and `mods ...` are all covered.

## Standard layout

```text
<workspace>/
├── .game/                 recovered Godot project
├── .tools/                GodotSteam, GDRE, other tools
├── .deps/                 git clones of dependency repositories (gitignored)
├── .import/               import-cache staging for packaging
├── mods-unpacked/         your mod sources (committed); each mod may have .brotato-playtest.json
├── docs/mods/             per-mod changelogs (optional, committed)
├── dist/                  built zips
├── .brotato.json          layout marker
└── .gitignore
```

## `init` (including `--no-link`)

1. Create the directories: `.game/`, `.tools/`, `.deps/`, `.import/`, `mods-unpacked/`, `dist/`.
2. Create `.brotato.json`:

   ```json
   {
     "layout": "standard",
     "paths": {
       "game": ".game",
       "tools": ".tools",
       "mods": "mods-unpacked",
       "import": ".import",
       "dist": "dist",
       "deps": ".deps"
     },
     "editor_mods": "link",
     "deps": []
   }
   ```

3. Unless these lines are already present, add them to `.gitignore` (a header comment such as
   `# Brotato modding workspace (generated; see .brotato.json)` is optional):

   ```text
   .game/
   .tools/
   .import/
   dist/
   .deps/
   ```

4. Create the editor view: `.game/mods-unpacked` should be a directory junction or symlink to
   `mods-unpacked/`.

   POSIX:

   ```sh
   ln -s ../mods-unpacked .game/mods-unpacked
   ```

   Windows (PowerShell, absolute paths are safest):

   ```powershell
   cmd /c mklink /J "$PWD\.game\mods-unpacked" "$PWD\mods-unpacked"
   ```

   `init --no-link` means: skip this link and use `sync` instead after every change.

5. Verify the directories, `.brotato.json`, `.gitignore`, and `.game/mods-unpacked` exist.

## `link`

Create `.game/mods-unpacked` only if it is missing and `.game/` and `mods-unpacked/` both exist:

- POSIX: `ln -s ../mods-unpacked .game/mods-unpacked`
- Windows: `cmd /c mklink /J "<root>\.game\mods-unpacked" "<root>\mods-unpacked"`

Do not replace an existing real directory: a real `.game/mods-unpacked` directory is interpreted
as sync mode. Do not replace an existing link either; leave it in place.

## `sync`

1. Confirm `.game/mods-unpacked` is **not** a junction/symlink. If it is, sync mode is not active
   and nothing should be overwritten.
2. Copy the contents of `mods-unpacked/` into `.game/mods-unpacked/` additively. Existing stale
   files in the destination are kept.

   - POSIX: `cp -a mods-unpacked/. .game/mods-unpacked/`
   - Windows: `robocopy mods-unpacked .game\mods-unpacked /E` (robocopy exit codes 0–7 mean
     success; no `/MIR` or `/PURGE`, because sync mode is additive)

## `check`

Confirm:

- `.game/`, `.tools/`, `.deps/`, `.import/`, `mods-unpacked/`, and `dist/` exist.
- `.brotato.json` exists.
- `.game/mods-unpacked` exists (link or directory).
- Informational: `.game/project.godot`, `.game/steam_data.json`, and the generated `.gitignore`
  lines exist.

## `stage-imports`

This prepares compiled import-cache files for packaging. It does not build the zip.

1. Open the recovered project in Godot first so `.game/.import/` exists and the mods' `.import`
   sidecars are up to date. If `.game/.import/` is missing, skip this command.
2. Find the `.import` sidecars in your **own** mod folders under `mods-unpacked/`; exclude
   dependency junction/symlink folders. In sync mode, also look under `.game/mods-unpacked/`, but
   skip any folder whose name is a dependency link.
3. From each sidecar, collect the filenames in `res://.import/<name>` references (for example in
   `dest_files`). The same name can appear in several sidecars; keep each unique name.
   - POSIX example over own mod folders:

     ```sh
     find mods-unpacked -type f -name '*.import' -print0 |
       xargs -0 grep -ho 'res://\.import/[^"]*' |
       sed 's#.*/##' | sort -u
     ```
   - PowerShell example over own mod folders:

     ```powershell
     Get-ChildItem mods-unpacked -Recurse -File -Filter *.import |
       Select-String -Pattern 'res://\.import/[^"]+' -AllMatches |
       ForEach-Object { $_.Matches.Value } |
       ForEach-Object { Split-Path -Leaf $_ } |
       Sort-Object -Unique
     ```

   If dependency links exist, point the search only at your own mod directories instead of
   recursing through the whole `mods-unpacked/` folder.
4. Create `.import/`, then for each unique name copy `.game/.import/<name>` to `.import/<name>`.
   Report any name that is missing from `.game/.import/`.
   - POSIX: `mkdir -p .import` and copy each file with `cp ".game/.import/<name>" ".import/<name>"`.
   - PowerShell: `New-Item -ItemType Directory -Force .import` and copy each file with
     `Copy-Item ".game\.import\<name>" ".import\<name>"`.
5. If no `.import` sidecars are found, open the project in the editor before retrying.

## `mods list [workspace]`

1. List the real directories directly under `mods-unpacked/` that contain `manifest.json`, in name
   order. Skip directory symlinks/junctions (dependency links), dot directories, and any folder
   without a manifest.
2. For each own mod, read the manifest and show:
   - the folder name (the mod id) and `version_number` (or `?` when absent);
   - required `dependencies` (or `none`);
   - optional `optional_dependencies` when present;
   - required dependency ids with no folder in `mods-unpacked/`, labeled `MISSING`;
   - whether `mods-unpacked/<Id>/.brotato-playtest.json` exists.
3. Warn when the manifest's `namespace-name` differs from the folder name.
4. Exclude dependency links from the listing. To include them, list the links separately.

## `mods new <Namespace> <Name> [workspace]`

1. Confirm the workspace has `.brotato.json` and `mods-unpacked/`.
2. Validate both name parts against `^[A-Za-z0-9_]{3,}$`; the mod id is
   `<Namespace>-<Name>`. Refuse if `mods-unpacked/<Id>` already exists (including a link).
3. Create `mods-unpacked/<Id>/`, then write `manifest.json`:

   ```json
   {
     "name": "<Name>",
     "namespace": "<Namespace>",
     "version_number": "0.1.0",
     "website_url": "",
     "description": "TODO: describe this mod.",
     "dependencies": [],
     "extra": {
       "godot": {
         "authors": ["TODO"],
         "compatible_mod_loader_version": ["6.3.0"],
         "compatible_game_version": ["1.2.0.6"]
       }
     }
   }
   ```

4. Write `mods-unpacked/<Id>/mod_main.gd`:

   ```gdscript
   extends Node

   const MOD_ID := "<Namespace>-<Name>"
   const LOG_NAME := "<Name>:Main"


   func _init() -> void:
       # Install script extensions here only; content registration belongs after
       # autoloads exist (_ready() + call_deferred).
       ModLoaderLog.info("Loaded " + MOD_ID, LOG_NAME)
   ```

5. Write the per-mod recipe `mods-unpacked/<Id>/.brotato-playtest.json`:

   ```json
   {
     "character": "character_well_rounded",
     "items": [],
     "weapons": [],
     "seconds": 12
   }
   ```

6. Write the per-mod publish metadata `mods-unpacked/<Id>/.brotato-publish.json`:

   ```json
   {
     "workshop_id": "",
     "preview": "",
     "visibility": "",
     "tags": [],
     "last_published_version": "",
     "last_published_at": "",
     "last_published_zip": ""
   }
   ```

7. Create `docs/mods/<Id>/` and write `CHANGELOG.md`:

   ```markdown
   # <Namespace>-<Name> changelog

   ## Unreleased
   ```

8. Tell the author to edit `authors`/`description`, implement the mod, and then validate/build/test.
   The `.brotato-playtest.json` and `.brotato-publish.json` files are workspace metadata; exclude
   them from release zips (the `brotato-test-and-publish` build fallback documents that exclusion).

## `deps add <git-url>`

1. Choose a clone folder name under `.deps/` from the URL's owner and repository — for example
   `https://github.com/BrotatoMods/Brotato-ContentLoader` becomes
   `.deps/BrotatoMods-Brotato-ContentLoader`. Use a unique name.
2. Clone it shallowly: `git clone --depth 1 <url> .deps/<folder>`.
3. Add the URL to the `"deps"` array in `.brotato.json` (keep it unique).
4. Find every folder in the clone that contains both `manifest.json` and `mod_main.gd`; skip
   `.git` directories. For each one, read the top-level `namespace` and `name` from its manifest
   and use `<namespace>-<name>` as the link name. Link it from `mods-unpacked/` to the clone
   folder:
   - POSIX: `ln -s "../.deps/<folder>/<path-to-mod>" "mods-unpacked/<namespace>-<name>"`
   - Windows: `cmd /c mklink /J "<root>\mods-unpacked\<namespace>-<name>" "<root>\.deps\<folder>\<path-to-mod>"`
   - If the target name already exists, leave it alone; never replace a real mod directory. A
     fresh dependency link can be left in place.
5. Make sure `.gitignore` lists the generated link names under `mods-unpacked/` (and `.deps/`).
6. Check required dependencies: read every `mods-unpacked/*/manifest.json` `dependencies` array
   and confirm each id has a folder in `mods-unpacked/`. Report missing pairs such as
   `Darkly77-ContentLoader -> Darkly77-Brotils`.

The common repositories (ModOptions, ContentLoader, Brotils, NewContentLoader) and the rule to
check each manifest's `compatible_game_version` are listed in `SKILL.md` and
`references/workspace-layout.md`.

## `deps sync`

1. Read the URLs in `.brotato.json` `"deps"`.
2. Compute the same clone folder names. For each URL:
   - if `.deps/<folder>/.git` exists: `git -C .deps/<folder> pull --ff-only`;
   - otherwise: `git clone --depth 1 <url> .deps/<folder>`.
   Report failed updates but continue with the others.
3. Recreate dependency links using the `deps add` linking steps.
4. Re-run the missing-dependency check.

## `deps link`

Run only the link-creation steps from `deps add` against the existing `.deps/` clones, then rerun
the missing-dependency check. No git network access is needed.

## `deps list`

Read the `"deps"` array from `.brotato.json`; for each URL show whether `.deps/<folder>` exists.
Also list the entries in `mods-unpacked/` that are links (junctions/symlinks).
