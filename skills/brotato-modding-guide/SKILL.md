---
name: brotato-modding-guide
description: Orient users in the Brotato modding skill suite — which skill to use for what, where they are now, and the next steps from idea to tested/published mod, including challenges, starting kits, and other progression work. Use when the user asks where to start, what they can do, which skill to use, how to work on several mods in one workspace, for a roadmap or overview, or for general Brotato modding guidance before a concrete task.
---

# Brotato Modding Guide

This skill only orients and routes. It does not create or change files — hand concrete work to the owning skill. Use it when the user wants direction rather than a specific edit.

## 1. Find out where the user is

Inspect the workspace first (read-only). Do not scaffold or edit anything here.

- `<workspace>/.brotato.json` → a workspace layout has been decided. Read `paths` and `deps` from it; other skills rely on those paths.
- `<workspace>/.game/project.godot` → the recovered game project likely exists.
- `<workspace>/mods-unpacked/<Namespace>-<Name>/` → they already have at least one mod.
- `<workspace>/dist/` → packaging has started; zips may exist.
- `%APPDATA%\Brotato\logs\modloader.log` → existence gives a clue they have launched the game with mods. Also check `<workspace>/.tools/test-user/` for isolated test runs.

Then state where they seem to be and give 1–3 next steps. Don't ask them to redo steps that are visibly done.

## 2. The suite at a glance

| Skill | Use it when | It produces / does |
|---|---|---|
| `brotato-workspace` | Starting a workspace, choosing a folder structure, adding a dependency mod, creating/listing multiple mods, working on several mods in one repository | Opt-in layout: `.game/`, `mods-unpacked/` (multiple own mods), per-mod playtest recipes/changelogs, `.deps/`, `.tools/`, `.import/`, `dist/`, marker `.brotato.json`; `mods list|new`; links; git-cloned dependency mods |
| `brotato-mod-setup` | New to modding, Godot/Steam errors, missing tools, need the recovered game project | Self-contained bootstrap (Steam library discovery, pinned/verified GodotSteam + GDRE, `.tools/`, `steam_data.json`, `steam_appid.txt`), recovery into `.game/`, editor verification |
| `brotato-mod-skeleton` | Creating a mod or fixing `manifest.json` / `mod_main.gd` / folder naming | Valid mod shell, dependencies, translations scaffolding, zip layout, manifest validation |
| `brotato-porting` | Porting an existing mod to a newer game build, replacing ContentLoader with NewContentLoader, or fixing a mod that broke after an update | Migration inventory, bundled-dependency cleanup, content-registration migration, API delta fixes, content/runtime verification |
| `brotato-script-extension` | Changing existing game behaviour (mechanics, singletons, menus) | Scripts that `extends "res://…"`; the only patching mechanism (no hook API) |
| `brotato-content-authoring` | Adding items, weapons, characters, stats, sets, content packs | `.tres` chains, set-based registration (`ItemSetData` + `UpdateData`), ContentLoader/NewContentLoader frameworks, character-body extensions |
| `brotato-effects` | Choosing/writing item/weapon/character effects and tooltips | Existing effect keys or custom `Effect` subclasses; stat effectiveness / `gain_stat_*` |
| `brotato-progression` | Challenges/unlock rewards, character-win detection, starting kits, unique items, class sets, stat effectiveness | `ChallengeData` + `chal_<character>` conventions, automatic vs choice starting gear, tier/price/stat tables, `WeaponData.sets`/`scaling_stats`, `StatGainsModificationEffect` |
| `brotato-ui-modding` | Tooltips, menus, HUD widgets, new tabs; text/BBCode/translations | UI injection recipes and text guidance |
| `brotato-mod-settings` | Options, a settings tab, persisted config | `config_schema` + `ModLoaderConfig`, ModOptions registration |
| `brotato-test-and-publish` | Validation/building for one or every own mod, isolated target or all-mods test launches, content smoke, gameplay playtest, progress/challenge checks, fresh profiles, unrelated-mod scan isolation, per-mod recipes, CSV import, packaged loop | `validate_mod`, `build_mod` (both with `--all`), `launch_test --smoke/--playtest/--progress` plus `--mod`/`--all-mods`/`--fresh-profile`, per-mod `.brotato-playtest.json`, `import_assets`, log reading, checklist |
| `brotato-publish` | Publishing a built zip, updating a Workshop item, preserving an existing title, recording an item id, scaffolding `WORKSHOP.md`, preview/tags/visibility, and per-mod publish bookkeeping | `publish_mod` (prepare/upload/record/page), headless GodotSteam upload, `.brotato-publish.json`, official-utility/branch fallback |
| `brotato-modding-guide` | Orientation, "which skill?", "what next?" | Routes to the skill above |

If one of these skills is not installed, install it with:
`npx skills add molatho/brotato-modding-skills --skill <skill-name>`.

## Recommended dependencies (use where they fit)

Encourage these established mods instead of re-implementing their job:

| Need | Dependency (manifest id) | Source repo |
|---|---|---|
| players can change settings | **ModOptions** — `dami-ModOptions` | <https://github.com/BrotatoMods/Brotato-Mod-Options> |
| more than trivial content (items, weapons, characters, …) | **ContentLoader** — `Darkly77-ContentLoader` + `Darkly77-Brotils` | <https://github.com/BrotatoMods/Brotato-ContentLoader>, <https://github.com/BrotatoMods/Brotato-Brotils> |
| content framework alternative | **NewContentLoader** — `Yoko-NewContentLoader` | <https://github.com/CYoJkoY/Yoko-NewContentLoader> |

- Fetch them with `brotato-workspace` `deps add <git-url>` — git-cloned into `.deps/` and linked into `mods-unpacked/`, not vendored. Declare them in the mod's `manifest.json` (`dependencies`, or `optional_dependencies` if the mod works without them).
- Check each dependency's `compatible_game_version` in its manifest before adopting it.
- **Where they don't fit, don't add them:** a mod with no player-facing settings or only one trivial content resource does not need ModOptions or a content framework. Use zero dependencies when that is simpler.
- Guidance by topic lives in `brotato-mod-settings` (ModOptions), `brotato-content-authoring` (ContentLoader / NewContentLoader), `brotato-mod-skeleton` (declaring dependencies), `brotato-workspace` (fetching/linking them).
- **Porting a ContentLoader-based mod?** Use `brotato-porting` for the NCL migration and bundled-dependency cleanup; do not layer NCL on top of the old bundled loader copies.

## 3. Roadmap: idea → published mod

1. **Workspace layout** — `brotato-workspace`: propose the standard layout and create it **only if the user agrees**; record the choice in `.brotato.json`.
2. **Toolchain and recovered game** — `brotato-mod-setup`: run the bootstrap helper (Steam library search, verified pinned GodotSteam + GDRE into `.tools/`, `steam_data.json` + `steam_appid.txt` into `.game/`), recover `Brotato.pck` into `.game/`, verify F5.
3. **Mod shell** — `brotato-mod-skeleton`: pick `<namespace>-<name>` (check both parts against `^[A-Za-z0-9_]{3,}$` *before* asking), create `manifest.json`, `mod_main.gd`, `extensions/`. In an existing workspace, `brotato-workspace`'s `mods new` also creates a minimal shell, per-mod playtest recipe, publish metadata, and changelog.
4. **The actual feature** — one or more of content authoring, effects, script extension, UI, settings. Content registration is set-based (`ItemSetData` + `UpdateData`) and deferred from `_ready()`, never direct `ItemService` appends from `_init()`. For challenges, unlock rewards, starting kits, unique items, weapon classes, or stat effectiveness, use `brotato-progression`.
5. **Test, then package** — `brotato-test-and-publish`: `validate_manifest` + `validate_mod`, `build_mod`, isolated `launch_test` (content `--smoke`; gameplay `--playtest` when custom runtime code is involved; `--progress --fresh-profile` for challenge/starting-kit chains; `--mod` for one mod, `--all-mods` for integration), `import_assets` for CSV translation scans, packaged loop (zip in a subscribed Workshop folder). Isolated target runs skip unrelated mods in the ModLoader editor options profile and restore it afterward.
6. **Publish** — `brotato-publish`: `publish_mod` preflight, `--new --upload` for a first item or `--upload` to update, `--workshop-page` for the manual page-copy checklist, `--record` after an official-GUI upload; stores `workshop_id`, version/date, zip path, preview/visibility/tags in the mod's `.brotato-publish.json`. Existing Workshop titles are preserved on update. The headless uploader needs the workspace GodotSteam tool but no Steam branch switch; the official GUI is the fallback.

**Porting an existing mod instead?** Start with `brotato-porting`: inventory the source mod, unbundle its dependencies, migrate its content registration and runtime APIs, then hand off to `brotato-test-and-publish` for content smoke, gameplay playtest, and packaging. `brotato-porting` covers old ContentLoader packs and packaged copies of modified dependencies.

Dependencies (e.g. ContentLoader) are handled by `brotato-workspace` (`deps add`); they are git-cloned to `.deps/` and linked into `mods-unpacked/` for the editor, never copied into your mod or committed. For packaged testing the Steam build loads subscribed Workshop mods, so subscribe to dependencies there.

## 4. Route by request

| The user says… | Use |
|---|---|
| "Where do I start?", "What can I do?", "Give me an overview" | This guide → then the next 1–3 steps below |
| "Do I need a folder structure?", "Where should files go?" | `brotato-workspace` |
| "I want multiple mods in one repo", "create another mod", "work on mods independently", "list mods" | `brotato-workspace` (`mods list/new`, branches/tags/changelogs, per-mod recipes) |
| "Install Godot / download tools / Steam library on D: / the game won't open / Steam errors / which Godot version?" | `brotato-mod-setup` |
| "Create a new mod", "write a manifest", "mod doesn't load" | `brotato-mod-skeleton` (then `brotato-test-and-publish` for load errors) |
| "Port my old mod to 1.2.0.6", "it broke after a game update", "replace ContentLoader with NewContentLoader" | `brotato-porting` |
| "It crashes or logs errors only once a run starts", "summon/clone/projectile errors" | `brotato-test-and-publish` (gameplay `--playtest`) |
| "Test only this mod", "test all my mods together", "playtest recipe" | `brotato-test-and-publish` (`--mod`, `--all-mods`, `.brotato-playtest.json`) |
| "Test my challenges/unlocks", "verify starting gear", "fresh profile", "unrelated mods pollute my test logs" | `brotato-test-and-publish` (`--progress`, `--fresh-profile`, isolated target `--mod` scan isolation) + `brotato-progression` |
| "Change how X behaves", "patch a function", "hook into…" | `brotato-script-extension` |
| "Add a weapon / item / character", "my content doesn't appear" | `brotato-content-authoring` (set-based registration; prefers ContentLoader/NewContentLoader) + `brotato-effects` for the effects |
| "Add a challenge/unlock", "starting items aren't granted", "unique item/tier/price", "weapon class/scaling", "damage effectiveness" | `brotato-progression` (with `brotato-content-authoring` for registration and `brotato-effects` for custom effect classes) |
| "My character still looks like a potato" / character preview art | `brotato-content-authoring` (its character-visuals reference; player + character-panel extensions) |
| "Add ModOptions", "why not use a known framework?" | `brotato-workspace` for the dependency + the owning skill (`brotato-mod-settings`, `brotato-content-authoring`) |
| "What effect is available?", "custom item effect", "tooltip shows the wrong number" | `brotato-effects` |
| "Add a tooltip / menu tab / HUD widget" | `brotato-ui-modding` |
| "Add options / a settings tab / remember a setting" | `brotato-mod-settings` (use ModOptions; and `brotato-ui-modding` if it needs a custom page) |
| "Use ContentLoader / a dependency mod / X requires Y" | `brotato-workspace` (`deps add`) plus `brotato-content-authoring` for the framework style |
| "Zip / .import / validate references / content smoke, progress or gameplay playtest / CSV import / test in the real game" | `brotato-test-and-publish` |
| "Publish / update a Workshop item", "preserve my Workshop title", "preview/tags/visibility", "WORKSHOP.md", "record a workshop id", "official uploader/branch" | `brotato-publish` |
| "It works in the editor but not when packaged" | `brotato-test-and-publish` (packaged loop) |
| "Is Brotato Godot 4?" | `brotato-mod-setup` |

## 5. Short recipes

**Add a weapon or item**
1. No workspace yet? `brotato-workspace` → `brotato-mod-setup` → `brotato-mod-skeleton`.
2. `brotato-content-authoring` for the `.tres` chain and registration — use ContentLoader (`Darkly77-ContentLoader` + `Darkly77-Brotils`) or NewContentLoader (`Yoko-NewContentLoader`) once content is more than trivial, fetched with `brotato-workspace` `deps add`; `brotato-effects` for each effect; `brotato-ui-modding` if it needs new text/translation rows.
3. `brotato-test-and-publish` to verify in the packaged loop.

**Add a challenge, unlock reward, or starting kit**
1. `brotato-progression` for ChallengeData/reward registration, character-win naming, automatic starting effects vs choice pools, and item/weapon conventions.
2. `brotato-content-authoring` for the content-set registration around those resources; `brotato-effects` if a custom effect class is needed.
3. `brotato-test-and-publish` — `launch_test --mod <ModId> --progress --fresh-profile`; verify the reward chain and `starting_inventory` (or use `--playtest` for runtime behavior).

**Change an existing mechanic**
1. `brotato-mod-skeleton` (if the mod shell does not exist).
2. `brotato-script-extension` for the extension script and its registration in `mod_main.gd`.
3. `brotato-test-and-publish`.

**Add a settings tab**
1. `brotato-mod-skeleton`; 2. fetch ModOptions (`dami-ModOptions`) with `brotato-workspace` `deps add` and declare it; 3. `brotato-mod-settings` for the schema and ModOptions registration; 4. `brotato-ui-modding` if the page needs custom UI; 5. `brotato-test-and-publish`.

**Add another mod / work on multiple mods**
1. `brotato-workspace` — `mods list` to see existing own mods; `mods new <Namespace> <Name>` for a minimal shell plus per-mod recipe, publish metadata, and changelog; then `brotato-mod-skeleton` for manifest/layout details.
2. Keep changes path-scoped: daily work on `main`, longer work on `mod/<ModId>/<topic>`, merge back; release tags use `<ModId>@<version>` matching the manifest version.
3. `brotato-test-and-publish` — `launch_test --mod <ModId>` for the target plus required dependencies or `--all-mods` for integration; per-mod recipes live in each mod's `.brotato-playtest.json`.

**Publish a release**
1. `brotato-test-and-publish` — build the zip and run the packaged loop.
2. `brotato-publish` — `publish_mod <mod-folder>` preflight, then `--new --upload` (first time) or `--upload` (update). Use `.brotato-publish.json` for preview/tags/visibility and bookkeeping; `--workshop-page` to scaffold `docs/mods/<ModId>/WORKSHOP.md`; `--record <id>` after an official-GUI upload. Existing Workshop titles are retained on update.
3. Keep dependencies/descriptions/change notes/screenshots on the Steam Workshop page (or in `WORKSHOP.md` as copy); tag the source with `<ModId>@<version>`.

**Port an existing mod**
1. If there is no workspace/project yet, `brotato-workspace` → `brotato-mod-setup`.
2. `brotato-porting` for the source/target inventory, dependency unbundling, content-registration migration, and runtime API fixes.
3. `brotato-test-and-publish` for static validation, content smoke, gameplay playtest, and the packaged loop.

**Add a dependency mod (e.g. ContentLoader)**
1. `brotato-workspace` — `deps add <git-url>` (records the URL in `.brotato.json`, clones to `.deps/`, links mod folders into `mods-unpacked/`) and resolve its required dependencies (ContentLoader needs Brotils).
2. Declare the dependency in your own mod's `manifest.json`; do not bundle it.
3. `brotato-content-authoring` for how to use the framework's content style; `brotato-test-and-publish` for release (subscribe dependencies on the Workshop for packaged tests).

## 6. Facts to keep answers grounded

- Brotato is **Godot 3.6.1** with Godot 3 GDScript, not Godot 4; current game build **1.2.0.6**; Steam app id **1942280**.
- The Godot Mod Loader **6.3.0 is built into the game** (`res://addons/mod_loader/`); do not install a separate loader.
- There is **no hook API**; behaviour changes are script extensions (`extends "res://…"`, install from `_init`).
- Content is `Resource`/`.tres`, never JSON. Game 1.2.0.6 rebuilds items/weapons/characters from `base_game_item_set` + `ItemService.update_data_list`; register content as `ItemSetData` inside an `UpdateData` (direct `ItemService.*` appends are erased), invalidate the caches, call `ProgressData.refresh_active_update_data()`, `ProgressData.add_unlocked_by_default()`, then `ItemService.init_unlocked_pool()`. Register after autoloads exist: defer from `_ready()`, never `_init()`.
- Weapon `cooldown` is in ticks at 60/sec; `tier` is 0-indexed.
- A mod zip's root holds `mods-unpacked/<namespace>-<name>/` plus `.import/` for its own assets; dependencies are not bundled.
- Workspace layout is opt-in and recorded in `.brotato.json`; own mods are under `mods-unpacked/`, dependencies under `.deps/` linked in, editor link `.game/mods-unpacked`.
- Multiple mods share one workspace/repo: central `main`, longer work on `mod/<ModId>/<topic>`, release tags `<ModId>@<version>` matching the manifest version, per-mod changelogs at `docs/mods/<ModId>/CHANGELOG.md`, and per-mod recipes at `mods-unpacked/<ModId>/.brotato-playtest.json` (excluded from zips).
- Always start a **fresh run** after changing the mod set. Test launches should use the isolated profile (`launch_test`); when launching manually use `DebugService → Disable Saving`. Use `--mod <ModId>` for the target plus its required closure, or `--all-mods` to load every workspace mod.
- The content smoke (`launch_test --smoke`) checks registration/unlock state only. The gameplay playtest (`launch_test --playtest`) starts a real run and scans logs for runtime errors; use it for summons, clones, projectiles, animation tracks, and item triggers. The progress test (`launch_test --progress --fresh-profile`) completes configured challenges, checks reward unlocks, and reports/validates the automatic starting inventory.
- Progress test details: character-win challenge ids are `chal_<character suffix>`; the engine derives them from `CharacterData.name` (not `my_id`). `CharacterData.starting_items`/`starting_weapons` are starting-choice pools; fixed automatic gear uses `starting_item`/`starting_weapon` effects with `storage_method = KEY_VALUE`. In isolated target mode the launcher temporarily disables unrelated mods in the ModLoader editor options profile and restores it; `--fresh-profile` clears only the isolated profile.
- Never distribute the decompiled game or dependency mods.
- Publishing metadata is per mod in `mods-unpacked/<ModId>/.brotato-publish.json`; it holds the Workshop id, preview, visibility, tags, and last version/date/zip. `publish_mod --workshop-page` scaffolds `docs/mods/<ModId>/WORKSHOP.md` for the manual page copy. Existing Workshop titles are retained on update. The official `GodotWorkshopUtility.exe` is GUI-only; `brotato-publish`'s headless uploader uses the workspace GodotSteam tool and does not need the Steam `modding` branch. Switch to `modding` only to install the official GUI utility if it is missing.

## 7. How to answer

- Before proposing a mod namespace/name (or asking the user to approve one), check each part against `^[A-Za-z0-9_]{3,}$`; the id is `namespace-name`, has exactly one hyphen, and the folder must match it. Do not propose an id you have not checked.
- Lead with where the user seems to be and one concrete next step; name the owning skill.
- Give 1–3 steps, not the whole table, unless they asked for an overview or roadmap.
- Point to the owning skill for details rather than re-explaining its whole workflow here.
- If a named skill is missing, give the install command above.
- If the user won't run scripts from this repository, tell the agent to use the manual fallback
  README in the owning skill's scripts directory; it covers the same steps without executing
  repository code.
- Do not create files or links from this skill — only the owning skill should do that, and `brotato-workspace` only after consent.
