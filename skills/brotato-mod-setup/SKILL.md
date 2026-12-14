---
name: brotato-mod-setup
description: Set up a Brotato modding environment from scratch for Godot 3.6 — run the bootstrap helper (discover the Steam library, download pinned/checksummed GodotSteam and GDRE Tools into .tools/, copy steam_data.json and steam_appid.txt), recover Brotato.pck with GDRE, author in mods-unpacked, and confirm the game boots from the editor. Use when the user wants to start modding Brotato, get Godot running for Brotato, download the tools, set up a modding project, or recover the game's decompiled project.
---

# Brotato Mod Setup

Get (or repair) a working Brotato modding environment: Godot 3.6 + GodotSteam, a recovered game project, and a place to put mods. If the project already opens and runs in the editor and `mods-unpacked/` exists, skip to step 4.

**Workspace layout.** The suite can place everything in a standard workspace (see the `brotato-workspace` skill): `.game/` for the recovered project, `.tools/` for the toolchain, and `mods-unpacked/` at the workspace root. If `.brotato.json` exists at the workspace root, read its `paths` and use them. If no layout has been chosen, offer the standard one through `brotato-workspace` and create it only if the user agrees. Without a workspace layout, use the paths the user gives and the generic `<project>` / `<tools>` wording below.

**No-trust fallback:** if the user or environment won't run scripts from this repository, use the
manual download/extract/copy steps in `scripts/README.md` instead of `bootstrap_tools`.

## When to use

- The user is new to Brotato modding and needs an environment.
- The user asks which Godot version Brotato uses, or why Godot throws Steam errors.
- The project is missing, or the editor toolchain is broken.
- You need the decompiled game to look up vanilla code and data.

## Facts to carry into the answer

- Brotato is **Godot 3.6.1** (`Godot Engine v3.6.1.stable.custom_build`), not Godot 4. GDScript uses `export(int) var`, `.method()` for super, `yield`, `PoolStringArray`.
- Use **GodotSteam v3.28** (Godot 3.6 build), fetched from the pinned Codeberg release. Vanilla Godot lacks Steam bindings and Brotato's `Platform` singleton needs them.
- The Mod Loader is **built into the game** at `res://addons/mod_loader/` (reports 6.3.0). Never install a separate loader.
- Steam app id **1942280**; current game build **1.2.0.6**.
- There is **no hook API**; behaviour is changed through script extensions.
- Do not publish or commit the decompiled game; only mod files should be public.

## Workflow

### 1. Fetch the tools and `steam_data.json`

Use this skill's bootstrap helper (start with the first variant that exists in the environment):

```bash
python scripts/bootstrap_tools.py <workspace> [--game-dir <.../Brotato>]
powershell -ExecutionPolicy Bypass -File scripts/bootstrap_tools.ps1 <workspace> [-GameDir <...\Brotato>]
bash scripts/bootstrap_tools.sh <workspace> [--game-dir <.../Brotato>]
```

It reads the Steam registry entry and `steamapps/libraryfolders.vdf` (so libraries on `D:\` or other drives are found — `--game-dir` overrides), downloads the pinned **GodotSteam v3.28** (Codeberg) and **GDRE v2.7.4** (GitHub), verifies their SHA-256, extracts them under `<workspace>/.tools/` (`gdre/`, `godotsteam/`), and copies the game's `steam_data.json` plus `steam_appid.txt` (`1942280`) into `<workspace>/.game/`. It also prints the editor executable and the recovery command. `steam_appid.txt` is what stops the editor binary from relaunching the installed Steam game.

If the helper cannot run, use the pinned links and checksums in `references/environment.md`. The GodotSteam v3.28 GitHub asset URLs are dead; use the Codeberg release. Do not use the obsolete Godot 3.5 build some older wiki pages link to. Without the workspace layout, extract into `<tools>/` and copy `steam_data.json` into `<project>/` yourself.

### 2. Recover the game project

Open GDRE (`.tools/gdre/gdre_tools.exe` Windows, `.tools/gdre/gdre_tools.x86_64` Linux): *RE Tools → Recover Project*, browse to the game folder, double-click `Brotato.pck`, choose an output folder — with the workspace layout this is `<workspace>/.game/` — and click *Extract* (two passes: files, then resource conversion).

Headless equivalent (the bootstrap helper prints the exact command and paths):

```bash
<gdre-exe> --headless --recover="<install>/Brotato.pck" --output="<output>"
```

Expect most `.gd` files to decompile; some remain `.gdc` bytecode, comments are stripped, and `x: = 5` may appear where `var x := 5` is meant. The pck header reports engine 3.7.0 while the shipped exe reports 3.6.1 — build against 3.6 and never infer Godot 4.

**Expected recovery noise:** how many files remain `.gdc` varies by GDRE/game build, so do not gate on counts; GDRE may exit non-zero even when recovery succeeded (check that `project.godot` and the game trees exist); the editor may log a missing `res://addons/resave_scenes/plugin.cfg` and `ConvertStatEffect` errors while scanning. These are not mod failures. The first editor scan can take a while.

### 3. Verify the editor loop

Open `project.godot` with GodotSteam — with the workspace layout that is `<workspace>/.game/project.godot` — and press **F5**. The title screen should appear without Steam API errors. Do not export the project to test it — the loader behaves differently outside the editor, and `run/main_scene` is `res://pause.tscn`.

Before gameplay testing: `res://singletons/debug_service.tscn` → select `DebugService` → enable **Disable Saving** in the Inspector. `Unlock All Challenges` writes the save permanently — only with Disable Saving on.

### 4. Author the mod

```
# with the workspace layout (source of truth at the workspace root):
<workspace>/mods-unpacked/<namespace>-<name>/    # linked/synced into .game/mods-unpacked == res://mods-unpacked/
# without a workspace layout:
<project>/mods-unpacked/<namespace>-<name>/      # == res://mods-unpacked/<namespace>-<name>/
├── manifest.json
├── mod_main.gd
└── extensions/…
```

With the workspace layout, create the link once with the `brotato-workspace` skill (`init` does it, `link` re-creates it). After recovering the game into `.game/`, re-run `link` if `.game` was replaced.

- Dependencies go in sibling folders under `mods-unpacked/`, including their `.import` files. With the workspace layout, do not copy them in: use the `brotato-workspace` skill's `deps add <git-url>` (e.g. `Darkly77-ContentLoader` plus its required `Darkly77-Brotils`, or `dami-ModOptions` for settings) to git-clone them into `.deps/` and junction/symlink the mod folders into `mods-unpacked/`. The editor then sees your mods and the dependencies side by side.
- Custom assets must be imported by the editor. The generated `<asset>.import` sidecars are what you later ship; with the workspace layout run the `brotato-workspace` skill's `stage-imports` to copy the referenced compiled cache files from `.game/.import/` into the workspace `.import/` staging folder.
- Do not also mount zips in the editor: `load_resource_pack` wipes the virtual `res://`.

### 5. Iterate

Press F5, read the Debugger and Stack Trace, fix, repeat. Grep the recovered project (`.game/` with the workspace layout) for vanilla paths instead of guessing. `%APPDATA%\Brotato\logs\godot.log` has the full engine log; `modloader.log` has loader decisions.

## Choose the loop

| Task | Loop |
|---|---|
| logic, breakpoints, inspector, content data | editor: unpacked `mods-unpacked/`, F5 |
| zip layout, `.import`, workshop mounting, anything you ship | packaged: zip in a subscribed workshop folder (see `brotato-test-and-publish`) |

## Verification

- F5 reaches the title screen with no Steam API errors.
- `%APPDATA%\Brotato\logs\modloader.log` exists and lists your mod / paths.
- The mod folder exists under `mods-unpacked/` (workspace root with the layout), and `.game/mods-unpacked` is linked/synced so `res://` resolves it.

## Pitfalls

- Vanilla Godot floods the console with Steam errors — install GodotSteam.
- A non-zero GDRE exit, `.gdc` leftovers, a missing `resave_scenes` plugin warning, and `ConvertStatEffect` errors during the first scan are expected recovery noise — verify by opening `project.godot` and reaching the title screen.
- Do not assume the default `C:\Program Files (x86)\Steam` path; Steam libraries are discovered from `libraryfolders.vdf` or given with `--game-dir`/`-GameDir`.
- Missing `steam_appid.txt` makes the editor binary call `SteamAPI_RestartAppIfNecessary` and launch the installed game through Steam instead of the recovered project; the bootstrap helper creates it, and `brotato-test-and-publish`'s `launch_test` ensures it.
- Godot 4 syntax (`@export`, `await`, `Callable`, typed arrays) will not parse.
- Don't test by exporting the project; test in the editor, then test the packaged zip.
- Continuing an old run after changing mods very often crashes; always start a fresh run.
- With the workspace layout, always edit the workspace `mods-unpacked/`, not a separate copy under `.game/`; re-run `link` if the link is missing.
- Never redistribute the recovered game project.

## References

- `scripts/bootstrap_tools.py` / `.ps1` / `.sh` — tool bootstrap: Steam discovery, pinned downloads + checksums, extraction, `steam_data.json` copy.
- `references/environment.md` — versions, pinned links and checksums, Steam library discovery, recovery caveats, paths, steamcmd priming.
- `references/godot-3-vs-4.md` — syntax mapping and modding idioms for Godot 3.6.
