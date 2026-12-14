# Safe test launches, translation import, and runtime smoke tests

All three helpers are in `scripts/` (Python canonical, PowerShell, Bash). Each accepts the same
conceptual arguments; PowerShell uses `-Name` flags and the others use `--name` flags.

## Editor/test launch with an isolated profile

`launch_test` starts the recovered project with GodotSteam:

```bash
python scripts/launch_test.py <workspace> [--project <project>] [--godot <exe>] \
    [--no-window] [--smoke] [--smoke-out <json>] [--timeout SECONDS]

powershell -ExecutionPolicy Bypass -File scripts/launch_test.ps1 <workspace> \
    [-Project <project>] [-Godot <exe>] [-NoWindow] [-Smoke] [-SmokeOut <json>] [-Timeout SECONDS]

bash scripts/launch_test.sh <workspace> [--project <project>] [--godot <exe>] \
    [--no-window] [--smoke] [--smoke-out <json>] [--timeout SECONDS]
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
  `"fullscreen": false` for known Steam user ids (from `loginusers.vdf` and existing user data
  directories) and the `"user"` fallback. That is what makes `--no-window` work: the game no longer
  forces fullscreen from a saved profile.
- Runs the project from `<project>` as the working directory, like F5 from the editor.
- With `--timeout`, kills the game after N seconds. Without it the launcher waits until the game
  closes. A normal run that hits the timeout returns 0 (launch succeeded); a smoke run that hits the
  timeout fails.

Isolated logs are under `<workspace>/.tools/test-user/Brotato/<steamid>/logs/` on Windows/Linux
(and `.../Library/Application Support/...` on macOS) — not the real `%APPDATA%\Brotato\logs`.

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

## Runtime smoke test

The smoke helper is `references/examples/smoke_test.gd`; copy it next to `mod_main.gd` (or adapt its
checks). The launcher sets `BROTATO_SMOKE_TEST=1` and
`BROTATO_SMOKE_TEST_OUT=<workspace>/.tools/test-results/smoke_test.json` when `--smoke` is used.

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
python scripts/launch_test.py <workspace> --smoke --no-window
```

Exit 0 means the result file exists and contains `"ok": true`; exit 1 means a missing result,
timed-out run, or a failed check. The checks are deliberately runtime assertions: a static
validator cannot prove that extension scripts load against the current game build, that hashes
resolve, or that content became active.

## What this does not cover

- Source-level parse/load of Godot scripts. Use the editor's Debugger/Stack Trace, then the smoke
  run; a script that fails to parse will not execute its smoke helper.
- Packaged-workshop loading. Use a subscribed Workshop folder for that (see the main SKILL.md);
  `build_mod` verifies the zip layout and the import-cache entries it contains.
