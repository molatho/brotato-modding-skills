# Brotato modding environment

Godot 3.x toolchain. Facts marked **(verified)** come from the shipped game build 1.2.0.6 / ModLoader 6.3.0.

## Versions and identifiers

| Item | Value |
|---|---|
| Steam app id | **1942280** (not 1949740) |
| Current game build | **1.2.0.6** (`CrashReporter.VERSION`) |
| Engine | **Godot 3.6.1** custom build — not Godot 4 |
| Bundled Mod Loader | **6.3.0** (Brotato fork of GodotModding's loader; reports 6.3.0) |
| Mod loader location | `res://addons/mod_loader/` — **built into the game** |
| Steam library discovery | Do **not** assume `C:\Program Files (x86)\Steam`: the library may be on another drive (e.g. `D:\SteamLibrary`). Read the Steam registry entry plus `steamapps/libraryfolders.vdf`, or pass `--game-dir`. The bootstrap script does this. |
| Workshop content | `…/steamapps/workshop/content/1942280/<publishedfileid>/` |
| App id file | `<install>/steam_data.json` → `{ "app_id": "1942280", … }` |

Do **not** install a mod loader yourself; Brotato ships one and registers it as the autoloads `ModLoaderStore` and `ModLoader`.

## Workspace layout (optional, proposed by `brotato-workspace`)

The suite can wrap the project in a standard workspace:

| Path | Contents |
|---|---|
| `.game/` | recovered Godot project (GDRE output) |
| `.tools/` | GDRE, GodotSteam editor, steamcmd, downloader |
| `.deps/` | git clones of dependency mod repositories, linked into `mods-unpacked/` |
| `mods-unpacked/` | mod sources at the workspace root (source of truth) |
| `.import/` | import staging for packaging (filled by `stage-imports`) |
| `dist/` | built zips |
| `.brotato.json` | marker recording the chosen paths |

With that layout, `.game/mods-unpacked` is a junction/symlink to `../mods-unpacked` (or `sync` keeps a copy), so the editor still sees `res://mods-unpacked/`. Read `.brotato.json` at the workspace root when it exists; the scaffold is opt-in — propose it, never create it unasked. See `brotato-workspace`.

## Toolchain downloads

Use the bootstrap helper (pick the variant that runs in the environment):

```bash
python scripts/bootstrap_tools.py <workspace> [--game-dir <.../Brotato>]

powershell -ExecutionPolicy Bypass -File scripts/bootstrap_tools.ps1 <workspace> [-GameDir <...\Brotato>]
pwsh -File scripts/bootstrap_tools.ps1 <workspace> -GameDir <...\Brotato>

bash scripts/bootstrap_tools.sh <workspace> [--game-dir <.../Brotato>]
```

It discovers the Steam library (GitHub/Codeberg downloads need no Steam login), downloads the
pinned releases below, verifies their SHA-256, extracts them to `.tools/gdre/` and
`.tools/godotsteam/`, and copies the game's `steam_data.json` into `.game/`. It accepts
`--game-dir` when discovery fails (for example a non-standard install). The PowerShell variant
targets Windows; use Python or Bash on Linux/macOS/WSL.

Pinned releases:

- **GodotSteam v3.28 (Godot 3.6 build)** — use the **Codeberg** release, not the stale GitHub
  asset links: <https://codeberg.org/godotsteam/godotsteam/releases/tag/v3.28>.
  Vanilla Godot lacks Steam bindings and floods the console with Steam API errors; Brotato's
  `Platform` singleton needs them. *(The Brotato wiki's Modding_Notes page still links an obsolete
  Godot 3.5 build. Use 3.6 — the game ships 3.6.1.)*
- **GDRE Tools (gdsdecomp) v2.7.4** — <https://github.com/GDRETools/gdsdecomp/releases/tag/v2.7.4>.
  Used to recover `Brotato.pck` into an editable Godot project.

| Tool | Platform | Asset | SHA-256 |
|---|---|---|---|
| GodotSteam v3.28 | Windows 64 | `win64-g36-s161-gs328.zip` | `48a793803ccafc5c310c129543420c195ef1c2648f46285584a258490309ffde` |
| GodotSteam v3.28 | Linux 64 | `linux64-g36-s161-gs328.zip` | `3eb264ecbc15126ac0754efdb9e2fa7bf99dcea5ad97b2d7a26552686113dfb5` |
| GodotSteam v3.28 | macOS | `macos-g36-s161-gs328.zip` | `5d8b355aeae7156a8bb8ef15292e420df12a2f6974efebec1b09973fd20e72c7` |
| GDRE v2.7.4 | Windows | `GDRE_tools-v2.7.4-windows.zip` | `af24c563eee501effb194d83595de64696c32547b2246034dbfb891a24bfa0ad` |
| GDRE v2.7.4 | Linux | `GDRE_tools-v2.7.4-linux.zip` | `3dc4f1244dda62e41e0c952ac00a69e60e07f3b0d5a211164806bf9d41a54758` |
| GDRE v2.7.4 | macOS | `GDRE_tools-v2.7.4-macos.zip` | `a148b9509c2826fcc238e81c21005bf3128bdcee1a87c3f79ad943a205aa2170` |

Windows GodotSteam assets contain `godotsteam.36.editor.windows.64.exe`; Linux contains
`godotsteam.36.editor.linux.64`; macOS ships nested `macos_editor.zip`/`macos.zip`.

## Recover the game project

GUI: *RE Tools → Recover Project*, browse to the game folder, double-click `Brotato.pck`, choose an output folder — with the workspace layout this is `<workspace>/.game/` — then *Extract* (two passes: files, then resource conversion).

Headless (used to produce the reference project):

```bash
gdre_tools.exe --headless --recover="<install>/Brotato.pck" --output="<output>"
```

Recovery caveats:

- Most scripts decompile, but some remain `.gdc` bytecode. **How many depends on the GDRE version and
  game build — do not use counts as a pass/fail criterion**; success is `project.godot` plus the
  expected `entities/`, `items/`, `singletons/`, and `ui/` trees. Reference point: GDRE v2.7.4 on
  game 1.2.0.6 recovered 635 `.gd` and 598 `.gdc` in our run; other GDRE builds/versions differ.
- Comments are stripped; typed inference may appear as `x: = 5` (an artefact — write `var x := 5`).
- The pck header reports engine 3.7.0 while the shipped exe reports 3.6.1 — build against 3.6,
  never infer Godot 4.
- **GDRE may exit non-zero even when recovery succeeded.** Check the output tree (and
  `project.godot`) instead of the exit code.
- The recovered project references an editor plugin (`res://addons/resave_scenes/plugin.cfg`) that
  is not part of the recovered addons, and scanning may print `ConvertStatEffect` errors and
  `Index current_edited_scene = -1` editor errors. Both are expected recovery noise. The first
  editor scan can take a while; a title screen with no Steam API errors is the success signal.

## Make it run

1. Ensure `<install>/steam_data.json` is in the recovered project root (`.game/` with the workspace layout) — the bootstrap helper copies it; copy it by hand if you set tools up manually.
2. Ensure `steam_appid.txt` containing `1942280` is in the project root. Without it, `SteamAPI_RestartAppIfNecessary` can relaunch the **installed** game through Steam (writing to the real profile) instead of running the recovered project; the bootstrap helper and `launch_test` create it.
3. Open `project.godot` with GodotSteam — `.game/project.godot` with the workspace layout — press **F5**.
4. Success = the title screen appears without Steam API errors. Fix the environment before touching mod code.
5. Do not export the project to test it; the loader behaves differently outside the editor (`run/main_scene` is `res://pause.tscn`).

## Where to author a mod in the editor loop

```
# workspace layout (source of truth at the workspace root):
<workspace>/mods-unpacked/<namespace>-<name>/    # -> .game/mods-unpacked == res://mods-unpacked/
# without the workspace layout:
<project>/mods-unpacked/<namespace>-<name>/      # == res://mods-unpacked/<namespace>-<name>/
```

- Dependency mods go in sibling folders under `mods-unpacked/`, **including their `.import` files**. With the workspace layout use the `brotato-workspace` skill's `deps add <git-url>` instead: it clones the repo into `.deps/` and links its mod folders into `mods-unpacked/`, keeping them out of your own mods and out of git.
- Custom assets must be imported by the editor; the generated `<asset>.import` sidecars are what you later ship. With the workspace layout, `stage-imports` copies the referenced compiled cache files from `.game/.import/` into the workspace `.import/` staging folder for packaging.
- Do not also mount zips here — `load_resource_pack` wipes the virtual `res://` in the editor.
- With the workspace layout, re-run `link` after re-recovering `.game/` if `.game/mods-unpacked` went missing.

## Runtime / user directories

| What | Where |
|---|---|
| Saves, settings, run history | `%APPDATA%\Brotato\<steamid64>\` (`save_v3_0.json`, `settings.json`, `log.txt`) |
| Modloader log | `%APPDATA%\Brotato\logs\modloader.log` |
| Godot errors / stack traces | `%APPDATA%\Brotato\logs\godot.log` |
| Mod configs | `%APPDATA%\Brotato\configs\<mod_id>\default.json` |
| Mod profiles / cache | `%APPDATA%\Brotato\mod_user_profiles.json`, `mod_loader_cache.json` |

## Editor loop vs packaged loop

| | Editor loop | Packaged loop |
|---|---|---|
| Mod source | unpacked `mods-unpacked/` | `.zip` in a subscribed workshop folder |
| Loader flag | `steam_workshop_enabled = false` | `steam_workshop_enabled = true` |
| Catches | logic, breakpoints, inspector | zip layout, `.import`, workshop mounting |
| Must use for | day-to-day iteration | anything shipped |

See `brotato-test-and-publish` for the packaged loop.

## Development aids

- **DebugService** (`res://singletons/debug_service.tscn`): enable **Disable Saving** before testing. Inject weapons/items, jump waves, unlock content. `Unlock All Challenges` permanently writes the save and grants achievements — only with Disable Saving on.
- **Launch flags**: `--mods-path=<dir>`, `--configs-path=<dir>`, `--disable-mods`, `-v` / `-vv` / `-vvv` (log level), `--log-ignore=<a,b>`.
  `--mods-path` only applies when the workshop path is disabled (i.e. editor runs).

## Fetching reference mods for study

The SteamCommunity workshop page id of a mod can be fetched without owning the game via [SteamWorkshopDownloader](https://github.com/notSeilce/SteamWorkshopDownloader) (`+workshop_download_item 1942280 <id>` under the hood). Practical notes:

- Requires `selectolax<1.0` (`pip install "selectolax<1.0"`); newer versions raise `ImportError: Modest backend is deprecated`.
- The first run **always fails**: `steamcmd.exe` self-updates and exits non-zero (seen: exit code 7), surfaced as `steamclient.dll file not found`. Prime it once with `steamcmd.exe +login anonymous +quit`, then retry.
- If the game is installed and the mods are subscribed, the zips are already at `…/workshop/content/1942280/<id>/*.zip` — extract with any unzip tool.

Reference mods used to derive these skills: workshop ids `2944608034` (dami-ModOptions), `3657905142` (Yoko-NewContentLoader), `3670007327` (MoreGhostExpansionPack), `3019195689` (ImprovedTooltips), `3689927896` (BigMapSolo2), `3835466174` (Coop-SharedLootBoxes).
