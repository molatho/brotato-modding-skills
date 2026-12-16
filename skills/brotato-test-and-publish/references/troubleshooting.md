# Troubleshooting — failure mode to fix

## Where to look first

| Log | Path |
|---|---|
| Mod loader | `%APPDATA%\Brotato\logs\modloader.log` |
| Godot errors / stack traces | `%APPDATA%\Brotato\logs\godot.log` |
| Isolated test-run logs | `<workspace>/.tools/test-user/Brotato/logs/` (macOS: `<workspace>/.tools/test-user/Library/Application Support/Brotato/logs/`) |
| Game output in-game | the editor's Debugger / Stack Trace when running from source |

`modloader.log` prints the resolved workshop path, every zip it mounted, the load order, every script extension installed, and the reason a mod was rejected. Grep it for `FATAL`, `ERROR`, `SUCCESS`, `Initializing ->`, `Installing script extension`.

## Failure modes

| Symptom | Likely log line | Fix |
|---|---|---|
| Mod never initialises | `Mod directory name "x" does not match the data in manifest.json. Expected "namespace-name"` | Rename the folder to `namespace-name`. |
| Mod rejected | `Invalid name or namespace` / `Invalid semantic version` | Fix the manifest identity/version fields; run the manifest validator. |
| Mod rejected | `… is missing a required file: …/mod_main.gd` | Add `mod_main.gd` (and `manifest.json`). |
| Zip does nothing | `does not have the correct file structure` | Zip root must contain `mods-unpacked/<id>/…`; check you did not zip the parent folder. |
| Zip not seen at all | (no line) | In the Steam build the folder name must be a subscribed workshop id; a folder called `test` is skipped. Use the packaged loop. |
| Extension not applied | `The child script path '…' does not exist` | Install path typo; use `get_unpacked_dir().plus_file(...)`. |
| Extension has no effect | `Installing script extension` line missing | You never called `install_script_extension` (install in `_init()`), or the `extends "res://…"` target is wrong. |
| Script error | `godot.log` parse errors | Godot 4 syntax; check `@export`, `await`, typed arrays, `Callable`. |
| Script pauses | error in `godot.log` | A `yield` inside `_init()`; move deferred work to `_ready()`. |
| Item/weapon never in shop | (no error) | Register an `ItemSetData` + `UpdateData` (direct `ItemService.*` appends are overwritten by the 1.2.0.6 rebuild), then invalidate caches, `refresh_active_update_data()`, `add_unlocked_by_default()`, and `init_unlocked_pool()`; or `unlocked_by_default = false`; or effect key has no reader. |
| `null` lookups for content ids | (no error) | Missing `_generate_hashes()` / `my_id_hash` / `weapon_id_hash` at registration. |
| Missing textures | (no error) | `.import` entries for your own assets are not in the zip; run `build_mod`. |
| CSV translations never generated | (no error) | Do not use `--editor --quit` for the first scan; run `import_assets` and wait for the `.translation` files listed in the `.csv.import` sidecar. |
| Launching the editor binary restarts the real game | `Restarting game over Steam...` | `steam_appid.txt` is missing from the project root; use `launch_test`, which creates it. |
| Real save/profile changed by a test | — | You launched without isolation; use `launch_test` (`APPDATA`/`XDG_DATA_HOME` → `.tools/test-user`). |
| Crash when continuing a run | — | Start a **fresh run** after changing the mod set. |
| `--mod` rejected | `ERROR: unknown mod for --mod: …` | The target id is the folder name; list own mods with `brotato-workspace`'s `mods list`. |
| Isolated test fails on dependencies | `ERROR: --mod … has missing required dependencies: …` | `deps sync` / `deps add` the required deps. Required deps are inside the target closure; optional deps are not loaded. |
| Playtest uses the wrong scenario | launcher prints no `test recipe:` | Use `--mod <ModId> --playtest`; explicit `BROTATO_PLAYTEST_*` env vars override character/items/weapons and `--playtest-seconds` overrides `seconds`. |
| Unrelated mod config errors appear in an isolated target run | Extatonion/other mod config errors in `modloader.log` | Use `--mod <ModId>` without `--all-mods`. The launcher now temporarily adds the non-active mods to the ModLoader editor options profile's `disabled_mods` list, so they are skipped before manifest/config load. If it warns that the editor options profile is missing, restore/point the recovered project's ModLoader options; do not move other mod folders. Avoid concurrent editor sessions on that project. |
| Progress test says a challenge was already complete | `already_completed: true` in `progress.json` | Run with `--fresh-profile` so the isolated save is cleared; it never clears the real profile. |
| Challenge reward never appears | challenge found/completed but reward `unlocked` false | Ensure the reward resource is in the registered content set with the matching `reward_type`/id field, and the challenge is registered in both the item set and `ChallengeService`. See the `brotato-progression` skill. |
| Starting items are offered as choices instead of granted | no error; inventory missing the item | `CharacterData.starting_items`/`starting_weapons` are starting-choice pools. Use a character `Effect` with `key=item/weapon id`, `custom_key=starting_item`/`starting_weapon`, `storage_method=KEY_VALUE`, `value=count`. See the `brotato-progression` skill. |
| Starting inventory field missing from playtest result | old helper file | Re-copy `references/examples/playtest.gd`; current versions report `starting_inventory`. |
| All-mods target helper does not run | no `BROTATO_*_TEST` helper output | Add `--mod <ModId>`; helper examples check `BROTATO_SMOKE_TEST_MOD` / `BROTATO_PLAYTEST_MOD` / `BROTATO_PROGRESS_TEST_MOD`. |
| Progress test has no result | `PROGRESS FAIL: no result file written` | Add the `BROTATO_PROGRESS_TEST` hook and copy `references/examples/progress_test.gd`; verify the recipe's character/challenge ids. |
| Progress test fails inventory | `inventory_check.ok: false` | Inspect `starting_inventory`, `expected_starting_*`, and missing/extra maps. Remember automatic effects grant gear; choice pools do not. |
| Playtest fails on `init_effect_behaviors should only be called once` | assertion in `player.gd` | A script extension's `_ready()` called `._ready()`; remove the super call (the base `_ready` already runs). |
| Content smoke passes, but a live run logs errors | `SCRIPT ERROR: …` or `ERROR: Invalid …` only after the run starts | Run `launch_test --playtest` with the custom character/items/weapons that reach the changed code; fix the runtime path and rerun both modes. |
| Playtest has no result | `PLAYTEST FAIL: no result file written` | Add the `BROTATO_PLAYTEST` hook, or fix the configured character/item/weapon ids; the helper can also reject missing ids in its result. |
| Playtest reports only shutdown messages | `Condition "_first != nullptr"` / `MemoryPool` / resource cleanup at exit | These are known engine shutdown noise and are ignored; look for any remaining error lines. |
| Steam build ignores `mods_unpacked` or a local mods folder | no mod init line | Its Steam Workshop path is enabled; test zips in a subscribed Workshop item folder. |
| Settings tab missing | (no error) | ModOptions not ready when you registered (use `_ready()` + deferred + retry); wrong node path (`dami-` vs `Oudstand-`); dependency not subscribed. |
| Settings changed but UI stale | — | `set_value()` does not refresh the widget; re-set the control with signals blocked. |
| "My character doesn't appear" | — | `unlocked_by_default = false` hides it until a challenge unlock; set `true`. |
| Editor works, packaged does not | — | Test the zip path: `.import` packaging, zip layout, workshop folder filter. |
| Workshop folder ignored | — | `int(folder_name) in steam.getSubscribedItems()` is false. |
| Bad save data | — | `Unlock All Challenges` in DebugService permanently writes the save; always enable **Disable Saving** first. |

## Useful launch flags

| Flag | Effect |
|---|---|
| `--no-window` | run without a window; use with an isolated test profile (`launch_test --no-window`) so the saved fullscreen setting cannot override it |
| `--mods-path=<dir>` | override the non-workshop mods folder (only effective when workshop path disabled, i.e. editor) |
| `--configs-path=<dir>` | override `user://configs` |
| `--disable-mods` | force `enable_mods = false` |
| `-v` / `-vv` / `-vvv` | log level WARNING / INFO / DEBUG (`--log-warning`, `--log-info`, `--log-debug`) |
| `--log-ignore=<a,b>` | filter noisy mod names out of the log |

## Iterate quickly

- **Editor loop**: F5 with unpacked `mods-unpacked/`; DebugService for injected items/weapons, starting wave/gold, instant waves, no enemies.
- **Automated editor loop**: `launch_test` in an isolated profile, optionally `--smoke` for content, `--progress` for challenge rewards/starting kits, and `--playtest` for a live run; `--mod <ModId>` tests the target plus required deps, `--all-mods` tests integration with every workspace mod; add `--fresh-profile` for a clean challenge-chain run; `import_assets` for CSV translation import.
- **Packaged loop**: same zip into the subscribed workshop content folder, launch from Steam, read `modloader.log`.
- Always check `modloader.log` for the extension install lines before assuming your code is not running.
