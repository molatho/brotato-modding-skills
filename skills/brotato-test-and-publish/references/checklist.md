# Verification checklist for generated mods

## Static (before launching)

- [ ] Directory name is exactly `<namespace>-<name>`; both match `^[A-Za-z0-9_]{3,}$`.
- [ ] `version_number` is strict semver, ≤16 chars.
- [ ] Root keys present: `name, namespace, version_number, description, website_url, dependencies, extra`.
- [ ] `extra.godot` keys present: `authors, compatible_mod_loader_version, compatible_game_version`.
- [ ] No id appears in two relationship arrays; no self-reference; every referenced id has exactly one hyphen and ≥7 chars.
- [ ] `mod_main.gd` `extends Node` and has no `yield` in `_init`.
- [ ] Every extension's first line is `extends "res://<existing path>"` and that path exists in the recovered project.
- [ ] Every `load()` / `preload()` path is absolute `res://mods-unpacked/<id>/…` (not relative).
- [ ] Custom assets come with their `.import` entries in the zip; CSVs have a `.csv.import` and generated `.translation` files.
- [ ] GDScript is Godot 3.6 syntax (no `@export`, no `await`, no typed arrays).
- [ ] Content is registered through `ItemSetData` + `UpdateData` (not direct `ItemService` appends), after autoload initialization (deferred from `_ready()`, not `_init()`), and the registration ends with cache invalidation → `refresh_active_update_data()` → `add_unlocked_by_default()` → `init_unlocked_pool()`.
- [ ] Translation rows exist for every `name` / `text_key` used.
- [ ] If present, `.brotato-playtest.json` has a non-empty `character` string, string arrays for `items`/`weapons`/`challenges`/`expected_starting_items`/`expected_starting_weapons`, and an optional integer `seconds` >= 1.
- [ ] Built zip contains no `.brotato-*` workspace metadata files (such as the playtest recipe).

Run both validators and the builder (all variants exit 0 = OK, 1 = failure, 2 = usage/IO):

```bash
python  scripts/validate_manifest.py <mod-folder>
powershell -ExecutionPolicy Bypass -File scripts/validate_manifest.ps1 <mod-folder>
bash scripts/validate_manifest.sh <mod-folder>

python  scripts/validate_mod.py <mod-folder> --project <project>
powershell -ExecutionPolicy Bypass -File scripts/validate_mod.ps1 <mod-folder> -Project <project>
bash scripts/validate_mod.sh <mod-folder> --project <project>

python  scripts/build_mod.py <mod-folder> --project <project>
powershell -ExecutionPolicy Bypass -File scripts/build_mod.ps1 <mod-folder> -Project <project>
bash scripts/build_mod.sh <mod-folder> --project <project>
```

`validate_mod` reports missing `res://` targets, missing extension targets, assets/CSVs without
`.import` sidecars, and import-cache files that do not exist. `build_mod` writes the zip and
re-verifies its `mods-unpacked/<id>/…` and `.import/` entries. Add `--all <workspace>` to either
script to run it over every real own mod folder (dependency links are skipped).

## Runtime (after launching)

- [ ] Editor/test launches used the isolated profile (`launch_test`), not the real save profile.
- [ ] `modloader.log` shows `SUCCESS … <your>.zip loaded`, `Initializing -> <mod id>`, and one `Installing script extension: … <- …` line per extension.
- [ ] No `FATAL`/`ERROR` from `ModLoader:*` in `modloader.log`.
- [ ] `godot.log` has no script-parse errors attributable to your files.
- [ ] `launch_test --mod <ModId> --smoke` exits 0 and `.tools/test-results/smoke_test.json` has `"ok": true`; configured items/weapons/characters were found and unlocked.
- [ ] For runtime-only code paths (summons, clones, projectiles, animations, item triggers, structures), `launch_test --mod <ModId> --playtest` exits 0 with `.tools/test-results/playtest.json` containing `"ok": true`; inspect its `starting_inventory` when starting gear is relevant.
- [ ] For challenges, rewards, or automatic starting kits, `launch_test --mod <ModId> --progress --fresh-profile` exits 0 with `.tools/test-results/progress.json` containing `"ok": true`; the challenge was not already complete and the starting-inventory check passed.
- [ ] In a multi-mod workspace, the isolated target set is the mod plus required dependencies, and the all-mods set (`--all-mods`) is also verified for local integration. Isolated target runs skip unrelated mods via the temporary ModLoader `disabled_mods` edit and still restore the options profile afterward.
- [ ] The target's `.brotato-playtest.json` was used (the launcher prints `test recipe:`) and explicit env values/`--playtest-seconds` were not silently overriding the intended scenario.
- [ ] `BROTATO_SMOKE_TEST_MOD` / `BROTATO_PLAYTEST_MOD` / `BROTATO_PROGRESS_TEST_MOD` (when `--mod` is used) leave non-target helpers inactive.
- [ ] The playtest scenario includes the custom character/items/weapons that exercise the changed code; a base character alone is not enough.
- [ ] The playtest's log scan reports no unignored `SCRIPT ERROR` / `ERROR` / `FATAL` lines; known engine shutdown messages are ignored.
- [ ] Content appears via DebugService: `Add All Items` / `Add All Weapons`, or `Debug Items` / `Debug Weapons`.
- [ ] With settings: `%APPDATA%\Brotato\configs\<mod id>\default.json` (or the isolated equivalent) was created and contains your defaults.
- [ ] A fresh run starts without crashing, and an elite wave can be forced (`Spawn Specific Elite`) if relevant.
- [ ] If launched manually, saving was disabled during development (`DebugService → Disable Saving`); isolated runs do not write real saves.

## Publish readiness

- [ ] Tested in the **packaged** loop (zip inside a subscribed workshop folder), not only in the editor.
- [ ] Zip was produced/verified by `build_mod`; `.import` cache files and translation `.translation` files are present, and no `.brotato-*` metadata files are included.
- [ ] Release tag `<ModId>@<version>` matches the manifest version and the tested source.
- [ ] Manifest `compatible_game_version` lists every version actually tested.
- [ ] Dependencies declared in `manifest.json`, not bundled in the zip.
- [ ] Fresh run after subscribing works; no errors in either log.
- [ ] Ready for `brotato-publish`: run its `publish_mod` preflight, then `--new --upload` or `--upload` (or record an id after an official-GUI upload). The helper's headless uploader does not require a Steam branch switch; the official GUI fallback may.
