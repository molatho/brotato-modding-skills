# Safe test launches, translation import, content smoke tests, gameplay playtests, and progress tests

All three helpers are in `scripts/` (Python canonical, PowerShell, Bash). Each accepts the same
conceptual arguments; PowerShell uses `-Name` flags and the others use `--name` flags.

## Editor/test launch with an isolated profile

`launch_test` starts the recovered project with GodotSteam:

```bash
python scripts/launch_test.py <workspace> [--project <project>] [--godot <exe>] \
    [--no-window] [--mod <ModId>] [--all-mods] [--smoke] [--smoke-out <json>] \
    [--playtest] [--playtest-seconds SECONDS] [--playtest-out <json>] \
    [--progress] [--progress-out <json>] [--fresh-profile] [--timeout SECONDS]

powershell -ExecutionPolicy Bypass -File scripts/launch_test.ps1 <workspace> \
    [-Project <project>] [-Godot <exe>] [-NoWindow] [-Mod <ModId>] [-AllMods] \
    [-Smoke] [-SmokeOut <json>] [-Playtest] [-PlaytestSeconds SECONDS] \
    [-PlaytestOut <json>] [-Progress] [-ProgressOut <json>] [-FreshProfile] \
    [-Timeout SECONDS]

bash scripts/launch_test.sh <workspace> [--project <project>] [--godot <exe>] \
    [--no-window] [--mod <ModId>] [--all-mods] [--smoke] [--smoke-out <json>] \
    [--playtest] [--playtest-seconds SECONDS] [--playtest-out <json>] \
    [--progress] [--progress-out <json>] [--fresh-profile] [--timeout SECONDS]
```

What it does:

- Finds the recovered project (`<workspace>/.game` by default) and the GodotSteam editor under
  `<workspace>/.tools/godotsteam/`, or uses the overrides.
- Creates `<project>/steam_appid.txt` with `1942280` if missing. This is required: without it,
  `SteamPlatform` calls `SteamAPI_RestartAppIfNecessary(1942280)` and the **real installed game**
  is relaunched through Steam, writing to the real profile. With the file present, the API returns
  false and the recovered project keeps running.
- Sets the child process's user-data root to `<workspace>/.tools/test-user`
  (`APPDATA` on Windows, `XDG_DATA_HOME` on Linux, `HOME` on macOS) so saves, settings, logs, mod
  configs, and the cache are isolated. The launcher also pre-creates `settings.json` with
  `"fullscreen": false` and volume 0.1 on all four channels for known Steam user ids (from
  `loginusers.vdf` and existing user data directories) and the `"user"` fallback. That is what
  makes `--no-window` work: the game no longer forces fullscreen from a saved profile, and test
  audio starts quiet.
- Runs the project from `<project>` as the working directory, like F5 from the editor.
- With `--timeout`, kills the game after N seconds. Without it the launcher waits until the game
  closes. A normal run that hits the timeout returns 0 (launch succeeded); a smoke/playtest run that
  hits the timeout fails. In playtest mode the default timeout is the play duration plus 30 seconds.

Isolated logs are under `<workspace>/.tools/test-user/Brotato/logs/` on Windows/Linux (and
`<workspace>/.tools/test-user/Library/Application Support/Brotato/logs/` on macOS) — not the real
`%APPDATA%\Brotato\logs`. `godot.log` holds the engine/script errors; `modloader.log` holds mod load
and extension diagnostics.

Do **not** start GodotSteam with `--path` directly if you are not sure `steam_appid.txt` exists;
that is the situation that terminates the recovered process and launches the installed game.

## Mod selection and per-mod recipes

When the workspace has several mods under `mods-unpacked/`, `launch_test` can select the active mod
set. It scans each directory with a `manifest.json` (including dependency links), reads
`dependencies`, and writes `<workspace>/.tools/test-user/Brotato/mod_user_profiles.json` before
launch. ModLoader applies that isolated profile's `is_active` flags.

- `--mod <ModId>` (`-Mod`, `--mod`) activates the target and its **required** dependency closure
  only. It refuses an unknown target; a missing required dependency is an error. Optional
  dependencies are not loaded.
- `--all-mods` (`-AllMods`, `--all-mods`) activates every mod in `mods-unpacked/`. With `--mod` on
  the same command, the target's recipe/helper is still used, but all mods load (integration mode).
- With neither flag, all mods are active. This matches the pre-multi-mod behavior.
- The profile is rewritten on every launch, so a previous isolated run does not silently disable
  mods in the next run.
- Inactive mods are not initialized. ModLoader normally still reads every mod's manifest/config
  during setup, which can surface unrelated config errors (for example from Extatonion). In isolated
  mode (`--mod` without `--all-mods`), `launch_test` now also temporarily writes the non-active mods
  into the ModLoader **editor** options profile's `disabled_mods` list, so `_setup_mods()` skips
  those folders entirely. The exact options file is backed up and restored after the process exits.
  This is the supported "do not touch/move other mod folders" isolation path. If the options profile
  is missing, the launcher warns and falls back to the user-profile-only isolation.
- Do not run an isolated test concurrently with an editor session that uses the same recovered
  project: the temporary `disabled_mods` edit is in that project's
  `addons/mod_loader/options/profiles/editor.tres`. The launcher restores it on normal exit.
- `--fresh-profile` (PowerShell `-FreshProfile`, Bash `--fresh-profile`) deletes only
  `<workspace>/.tools/test-user/Brotato` before launch and recreates minimal settings. It never
  touches the real `%APPDATA%/Brotato`/user profile. Use it with `--progress` when the challenge
  chain must be tested from a clean save.

`--mod` also directs test helpers to the target. The launcher sets
`BROTATO_SMOKE_TEST_MOD=<ModId>` / `BROTATO_PLAYTEST_MOD=<ModId>` /
`BROTATO_PROGRESS_TEST_MOD=<ModId>`; the local helper examples check those variables and
`queue_free()` when their own `mod_id` differs. That lets a single all-mods run execute only the
target mod's helper.

### Per-mod test recipe

File: `mods-unpacked/<ModId>/.brotato-playtest.json`

```json
{
  "character": "character_my_character",
  "items": ["item_my_thing"],
  "weapons": ["weapon_my_weapon"],
  "seconds": 12,
  "challenges": ["chal_my_character"],
  "expected_starting_items": ["item_start_a", "item_start_b"],
  "expected_starting_weapons": []
}
```

- Required: `character` (non-empty string).
- Optional: `items` and `weapons` (arrays of strings, default `[]`); `seconds` (integer >= 1,
  default 12).
- Progress-only optional fields: `challenges` (array of challenge ids; empty/omitted derives
  `chal_<character_id without the character_ prefix>`), `expected_starting_items`, and
  `expected_starting_weapons` (arrays of ids; duplicates express counts). An omitted expected array
  means "do not assert"; an explicit empty array means "assert none". The helper expects the
  post-automatic-kit item/weapon multiset, not `character.starting_weapons` choices.
- This file is developer metadata; `build_mod` excludes every `.brotato-*` file, and the manual
  build fallback says to leave it out.
- With `--mod <ModId> --playtest`, the launcher reads it and supplies defaults through
  `BROTATO_PLAYTEST_CHARACTER`, `..._ITEMS`, `..._WEAPONS`, and `..._SECONDS`. Explicit environment
  variables for character/items/weapons win; `--playtest-seconds` wins for seconds.
- With `--mod <ModId> --progress`, the launcher supplies `BROTATO_PROGRESS_TEST_CHARACTER`,
  `..._CHALLENGES`, `..._EXPECTED_ITEMS`, and `..._EXPECTED_WEAPONS` the same way (explicit
  inherited environment variables win). The progress helper does not add the recipe's `items` or
  `weapons`; it tests challenge rewards and the automatic starting kit.
- A missing recipe prints a warning and leaves the helper's own defaults/env active. An invalid
  recipe is an error. Without `--mod`, no recipe is loaded.
- The helper's item/weapon environment handling uses `OS.has_environment`, so an explicit empty
  recipe array clears the helper's built-in defaults. Expected-starting arrays use an internal
  non-empty sentinel when empty so PowerShell can still pass the "assert none" state.

## Translation CSV import

Godot 3.6 does not complete the first filesystem scan with `--editor --quit`; translation CSV files
are generated only after a real editor scan finishes. `import_assets` opens the editor and polls the
`.csv.import` sidecars until every `dest_files` `.translation` exists:

```bash
python scripts/import_assets.py <workspace> [--project <project>] [--godot <exe>] \
    [--timeout 120] [--no-window] [--keep-open]

powershell -ExecutionPolicy Bypass -File scripts/import_assets.ps1 <workspace> ...

bash scripts/import_assets.sh <workspace> ...
```

- It searches `*.csv` under the project and `<workspace>/mods-unpacked/`.
- It waits for `<csv>.csv.import` to appear, then for every `.translation` in `dest_files`.
- On success it closes the editor (or leaves it open with `--keep-open`); it exits 1 on timeout or
  if the editor exits early, listing the still-missing files.
- If there are no CSV files it is a no-op (exit 0).
- `--no-window` lets the scan run without showing the editor window; use `--keep-open` if you want
  to work in the editor afterwards.

## Content smoke test

The smoke helper is `references/examples/smoke_test.gd`; copy it next to `mod_main.gd` (or adapt its
checks). The launcher sets `BROTATO_SMOKE_TEST=1` and
`BROTATO_SMOKE_TEST_OUT=<workspace>/.tools/test-results/smoke_test.json` when `--smoke` is used.
This mode only checks content registration and unlock state; it does not start a run.

In `mod_main.gd`:

```gdscript
func _ready() -> void:
    # content registration is also deferred from _ready() (see content-authoring)
    if OS.get_environment("BROTATO_SMOKE_TEST") == "1":
        var smoke = preload("res://mods-unpacked/MyName-CoolThing/smoke_test.gd").new()
        smoke.mod_id = MOD_ID
        smoke.content_set_id = CONTENT_SET_ID
        smoke.item_ids = ["item_my_thing"]
        smoke.weapon_ids = ["weapon_my_weapon"]
        smoke.character_ids = ["character_my_character"]
        add_child(smoke)
```

The helper waits 0.75 s for deferred content registration, then checks each id against
`ItemService.get_items() / get_weapons() / get_characters()`, checks the `ProgressData.*_unlocked`
arrays (unless `require_unlocked = false`), checks that the content set id is in
`ProgressData.active_update_data`, writes the JSON result, prints it, and calls
`get_tree().quit(0/1)`. The result shape is:

```json
{
  "mod_id": "MyName-CoolThing",
  "ok": true,
  "checks": {
    "item:item_my_thing": {"found": true, "unlocked": true},
    "weapon:weapon_my_weapon": {"found": true, "unlocked": true},
    "character:character_my_character": {"found": true, "unlocked": true},
    "content_set:coolthing_content": {"found": true, "active": true}
  }
}
```

Run it through the safe launcher:

```bash
python  scripts/launch_test.py <workspace> --mod <ModId> --smoke --no-window
powershell -ExecutionPolicy Bypass -File scripts/launch_test.ps1 <workspace> -Mod <ModId> -Smoke -NoWindow
bash    scripts/launch_test.sh <workspace> --mod <ModId> --smoke --no-window
```

The smoke helper also honours `BROTATO_SMOKE_TEST_MOD`; add `--all-mods` only when the target's
helper should be the one that runs while every workspace mod is active.

Exit 0 means the result file exists and contains `"ok": true`; exit 1 means a missing result,
timed-out run, or a failed check. The checks are deliberately runtime assertions: a static
validator cannot prove that extension scripts load against the current game build, that hashes
resolve, or that content became active. They still do not prove that a live run works; use the
gameplay playtest below for runtime-only code paths.

## Gameplay playtest

The content smoke proves resources register; it does not exercise a wave. When changed code runs
only during gameplay (summons, clones, projectiles, animation tracks, item triggers, structures),
use the gameplay helper `references/examples/playtest.gd` as well. It is a separate helper; copy it
next to `mod_main.gd` and add this hook:

```gdscript
func _ready() -> void:
    if OS.get_environment("BROTATO_PLAYTEST") == "1":
        var playtest = preload("res://mods-unpacked/MyName-CoolThing/playtest.gd").new()
        playtest.mod_id = MOD_ID
        playtest.character_id = "character_my_character"
        playtest.weapon_ids = ["weapon_my_weapon_3"]  # optional
        playtest.item_ids = ["item_my_thing"]         # optional
        add_child(playtest)
```

- It waits 0.75 s for content registration, looks up the character/items/weapons, and fails cleanly
  (JSON `ok: false`, `missing` entries) if any configured id is missing.
- It resets `RunData`, adds the character and **all** of its `starting_weapons` (a playtest
  shortcut), adds the configured items/weapons, changes to `MenuData.game_scene`, then waits for
  `BROTATO_PLAYTEST_SECONDS` (the launcher sets it from `--playtest-seconds`, the inherited
  environment, the target mod's recipe, or the default 12).
- After `RunData.add_starting_items_and_weapons()` and before adding the extra test items/weapons,
  it records the resulting item/weapon counts in the result's `starting_inventory` field. That shows
  whether automatic starting-item/weapon effects actually granted gear. It does not validate the
  counts; use `--progress` with `expected_starting_*` for a strict starting-kit check.
- It writes `BROTATO_PLAYTEST_OUT` (default
  `<workspace>/.tools/test-results/playtest.json`), prints a marker, and quits.
- The launcher scans the current `godot.log` and `modloader.log` for runtime errors. It ignores the
  known engine shutdown-only lines (`Condition "_first != nullptr"`, object/resource cleanup,
  memory-pool cleanup) and fails on any remaining `SCRIPT ERROR`/`ERROR`/`FATAL` line.
- Configure the scenario with the target's
  `mods-unpacked/<ModId>/.brotato-playtest.json` (`--mod`), in the hook, or override it from the
  environment: `BROTATO_PLAYTEST_CHARACTER`, `BROTATO_PLAYTEST_WEAPONS` (comma-separated ids),
  `BROTATO_PLAYTEST_ITEMS` (comma-separated ids), `BROTATO_PLAYTEST_SECONDS`. The helper also
  honours `BROTATO_PLAYTEST_MOD` so only the targeted mod's helper runs in an all-mods launch.
- Explicit environment values beat the recipe for character/items/weapons; for seconds the order
  is `--playtest-seconds` > inherited `BROTATO_PLAYTEST_SECONDS` > recipe `seconds` > 12. The
  helper's presence-based handling means `"items": []` clears built-in defaults.

Run it through the same safe launcher:

```bash
python  scripts/launch_test.py <workspace> --mod <ModId> --playtest --no-window
powershell -ExecutionPolicy Bypass -File scripts/launch_test.ps1 <workspace> -Mod <ModId> -Playtest -NoWindow
bash    scripts/launch_test.sh <workspace> --mod <ModId> --playtest --no-window
```

Add `--all-mods` to load every mod while keeping the target recipe/helper. Use isolated mode for a
normal per-mod regression check and all-mods for local mod-to-mod integration.

Exit 0 means the result contains `"ok": true`, the run reached the end of the wait, and the logs
had no unignored errors. A missing helper/hook, a missing configured id, a scene-change failure, or
a timeout exits 1. The result shape is:

```json
{
  "mode": "playtest",
  "mod_id": "MyName-CoolThing",
  "ok": true,
  "character_id": "character_my_character",
  "weapon_ids": ["weapon_my_weapon_3"],
  "item_ids": ["item_my_thing"],
  "seconds": 12,
  "missing": {},
  "starting_inventory": {"items": {"item_my_start": 4}, "weapons": {"weapon_my_weapon": 1}}
}
```

A stress scenario is the point. For a summon/clone mod, configure the summoner character and the
item or weapon that creates the clone. Running a base character proves the launcher works, not that
the changed runtime paths work. `weapon_ids` can be a tier's `my_id` or a weapon family's
`weapon_id`; the helper picks the first matching resource.

## Progress test: challenges, rewards, and starting kits

Use `references/examples/progress_test.gd` when the mod adds challenges, unlock rewards, or
automatic starting gear. It is a separate helper; copy it next to `mod_main.gd` and add this hook:

```gdscript
func _ready() -> void:
    if OS.get_environment("BROTATO_PROGRESS_TEST") == "1":
        var progress = preload("res://mods-unpacked/MyName-CoolThing/progress_test.gd").new()
        progress.mod_id = MOD_ID
        progress.character_id = "character_my_character"
        add_child(progress)
```

Run it with a clean isolated save:

```bash
python  scripts/launch_test.py <workspace> --mod <ModId> --progress --fresh-profile --no-window
powershell -ExecutionPolicy Bypass -File scripts/launch_test.ps1 <workspace> -Mod <ModId> -Progress -FreshProfile -NoWindow
bash    scripts/launch_test.sh <workspace> --mod <ModId> --progress --fresh-profile --no-window
```

What it does:

- Waits for deferred content registration, then connects to `ChallengeService`.
- Uses the recipe/helper character and challenge list. If no challenge ids are supplied, derives
  `chal_<character suffix>` (for instance `character_my_hero` -> `chal_my_hero`). Missing challenge
  data fails.
- Calls `ChallengeService.complete_challenge(hash, false)` for each requested id. Passing `false`
  prevents platform-achievement reporting; the isolated profile is still used. A challenge that was
  already complete fails the run so a stale profile cannot produce a false chain pass; use
  `--fresh-profile`.
- Captures `challenge_completed` signals from cascaded completions (for example the Droid/Variant ->
  Flesh and Steel case) and verifies those rewards too.
- Checks the reward by `reward_type` and reward id against the matching `ProgressData.*_unlocked`
  list (`ITEM`/`WEAPON`/`CHARACTER`/`ZONE`/`CONSUMABLE`/`UPGRADE`/`SYSTEM`); `DIFFICULTY` rewards and
  null rewards are reported but not asserted.
- Resets `RunData`, adds the character, and calls `RunData.add_starting_items_and_weapons()` without
  adding `starting_weapons` choice-pool entries or recipe extras. It records item/weapon counts and
  compares them to `expected_starting_items` / `expected_starting_weapons` when those recipe fields
  are present. Duplicate ids express counts; an empty expected array asserts none.
- Writes `BROTATO_PROGRESS_TEST_OUT` (default
  `<workspace>/.tools/test-results/progress.json`), prints the result, and quits. The launcher scans
  the logs like playtest mode and applies the same shutdown-noise filters.

The result `ok` is false for a missing character/challenge, a challenge that was already complete, a
reward that did not unlock, a cascaded reward failure, an inventory mismatch, or a missing result.
The result shape includes:

```json
{
  "mode": "progress",
  "mod_id": "MyName-CoolThing",
  "ok": true,
  "character_id": "character_my_character",
  "challenge_ids": ["chal_my_character"],
  "challenges": [
    {
      "id": "chal_my_character",
      "found": true,
      "already_completed": false,
      "completed": true,
      "reward": {
        "type": "ITEM",
        "has_reward": true,
        "id": "item_my_reward",
        "checked": true,
        "unlocked": true
      }
    }
  ],
  "starting_inventory": {"items": {"item_my_start": 4}, "weapons": {}},
  "expected_starting_items": ["item_my_start", "item_my_start", "item_my_start", "item_my_start"],
  "expected_starting_weapons": [],
  "inventory_check": {"ok": true, "missing_items": {}, "extra_items": {}},
  "missing": {}
}
```

`expected_starting_*` is optional; when omitted, the inventory is printed but not asserted. The
progress mode does not start a live wave; use `--playtest` for runtime behavior. It also does not
verify a custom "one win completes extra challenges" extension; the vanilla reward-check path is
one completed challenge to its reward.

## What this does not cover

- Source-level parse/load of Godot scripts. Use the editor's Debugger/Stack Trace, then the smoke
  and playtest runs; a script that fails to parse will not execute its helper.
- A playtest only exercises the configured character, items, weapons, and duration. Run additional
  configurations for other runtime paths, and add explicit log/assertion markers if the helper must
  prove game state rather than merely survive without errors.
- Packaged-workshop loading. Use a subscribed Workshop folder for that (see the main SKILL.md);
  `build_mod` verifies the zip layout and the import-cache entries it contains.
