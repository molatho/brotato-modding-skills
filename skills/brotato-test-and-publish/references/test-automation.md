# Safe test launches, translation import, content smoke tests, and gameplay playtests

All three helpers are in `scripts/` (Python canonical, PowerShell, Bash). Each accepts the same
conceptual arguments; PowerShell uses `-Name` flags and the others use `--name` flags.

## Editor/test launch with an isolated profile

`launch_test` starts the recovered project with GodotSteam:

```bash
python scripts/launch_test.py <workspace> [--project <project>] [--godot <exe>] \
    [--no-window] [--smoke] [--smoke-out <json>] \
    [--playtest] [--playtest-seconds SECONDS] [--playtest-out <json>] [--timeout SECONDS]

powershell -ExecutionPolicy Bypass -File scripts/launch_test.ps1 <workspace> \
    [-Project <project>] [-Godot <exe>] [-NoWindow] [-Smoke] [-SmokeOut <json>] \
    [-Playtest] [-PlaytestSeconds SECONDS] [-PlaytestOut <json>] [-Timeout SECONDS]

bash scripts/launch_test.sh <workspace> [--project <project>] [--godot <exe>] \
    [--no-window] [--smoke] [--smoke-out <json>] \
    [--playtest] [--playtest-seconds SECONDS] [--playtest-out <json>] [--timeout SECONDS]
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
python  scripts/launch_test.py <workspace> --smoke --no-window
powershell -ExecutionPolicy Bypass -File scripts/launch_test.ps1 <workspace> -Smoke -NoWindow
bash    scripts/launch_test.sh <workspace> --smoke --no-window
```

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
- It resets `RunData`, adds the character and its starting weapons/items, adds the configured
  items/weapons, changes to `MenuData.game_scene`, then waits for `BROTATO_PLAYTEST_SECONDS` (the
  launcher sets it from `--playtest-seconds`; default 12).
- It writes `BROTATO_PLAYTEST_OUT` (default
  `<workspace>/.tools/test-results/playtest.json`), prints a marker, and quits.
- The launcher scans the current `godot.log` and `modloader.log` for runtime errors. It ignores the
  known engine shutdown-only lines (`Condition "_first != nullptr"`, object/resource cleanup,
  memory-pool cleanup) and fails on any remaining `SCRIPT ERROR`/`ERROR`/`FATAL` line.
- Configure the scenario in the hook or override it from the environment:
  `BROTATO_PLAYTEST_CHARACTER`, `BROTATO_PLAYTEST_WEAPONS` (comma-separated ids),
  `BROTATO_PLAYTEST_ITEMS` (comma-separated ids), `BROTATO_PLAYTEST_SECONDS`.

Run it through the same safe launcher:

```bash
python  scripts/launch_test.py <workspace> --playtest --no-window
powershell -ExecutionPolicy Bypass -File scripts/launch_test.ps1 <workspace> -Playtest -NoWindow
bash    scripts/launch_test.sh <workspace> --playtest --no-window
```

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
  "missing": {}
}
```

A stress scenario is the point. For a summon/clone mod, configure the summoner character and the
item or weapon that creates the clone. Running a base character proves the launcher works, not that
the changed runtime paths work. `weapon_ids` can be a tier's `my_id` or a weapon family's
`weapon_id`; the helper picks the first matching resource.

## What this does not cover

- Source-level parse/load of Godot scripts. Use the editor's Debugger/Stack Trace, then the smoke
  and playtest runs; a script that fails to parse will not execute its helper.
- A playtest only exercises the configured character, items, weapons, and duration. Run additional
  configurations for other runtime paths, and add explicit log/assertion markers if the helper must
  prove game state rather than merely survive without errors.
- Packaged-workshop loading. Use a subscribed Workshop folder for that (see the main SKILL.md);
  `build_mod` verifies the zip layout and the import-cache entries it contains.
