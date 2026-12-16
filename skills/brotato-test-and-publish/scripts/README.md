# Manual fallback — validation, build, launch, import, and playtest

The files in this directory are conveniences. If you or the user do not want to execute code from
this repository, use these steps instead. They cover every helper in this directory:
`validate_manifest`, `validate_mod`, `build_mod`, `launch_test` (including its content-smoke,
gameplay-playtest, progress/challenge, fresh-profile, multi-mod selection, scan-isolation, and
per-mod recipe behavior), and `import_assets`.

Run commands from the workspace root; use the platform-appropriate form. `--project` in the
Python/Bash examples means the recovered Godot project folder (usually `.game/`), and
`--out`/`-Out` in `build_mod` is the destination folder for the zip.

## `validate_manifest`

Run the same static manifest checks listed in the `brotato-mod-skeleton` skill's manual fallback:

- Folder name is exactly `<namespace>-<name>`; both halves match `^[A-Za-z0-9_]{3,}$`.
- `version_number` is `x.y.z` semver (strict, no leading zeros or suffix, ≤16 characters).
- Root keys: `name`, `namespace`, `version_number`, `description`, `website_url`,
  `dependencies`, `extra`.
- `extra.godot` keys: `authors`, `compatible_mod_loader_version`, `compatible_game_version`.
- Each id in `dependencies`, `optional_dependencies`, `incompatibilities`, and `load_before` is
  `namespace-name` (exactly one hyphen, ≥7 chars, valid halves), not this mod's own id, and not
  repeated across the overlapping relationship arrays.
- `manifest.json` and `mod_main.gd` exist; `mod_main.gd` declares `extends Node` (warn if not).
- JSON parses.

The full checklist is in `references/checklist.md`.

## `validate_mod`

Do this after the manifest is valid.

1. Collect every `.gd`, `.tscn`, `.tres`, `.import`, and `.gdshader` file in the mod folder.
2. For each text file, find every literal `res://...` reference. For `.gd` files, ignore comments
   (anything after `#` on a line). Ignore dynamic references containing `%`, `{`, `}`, or `*`.
   - POSIX starting point:
     `grep -RInE 'res://' --include='*.gd' --include='*.tscn' --include='*.tres' --include='*.import' --include='*.gdshader' mods-unpacked/<id>`
   - PowerShell starting point:
     `Get-ChildItem mods-unpacked\<id> -Recurse -File -Include *.gd,*.tscn,*.tres,*.import,*.gdshader | Select-String -Pattern 'res://[^"\s]+'`
3. Resolve each reference and check it exists:
   - `res://mods-unpacked/<rest>` → `<mods-root>/<rest>` (the folder that contains the mod, usually
     `<workspace>/mods-unpacked/`; if the mod is under a project's `mods-unpacked/`, use that).
   - `res://.import/<name>` → `<project>/.import/<name>` or `<workspace>/.import/<name>`.
   - any other `res://...` → `<project>/<path>`.
   A reference to a directory counts as existing if that directory exists. Record the referencing
   file for any missing target.
4. Check imported assets: every file with extension `.png`, `.jpg`, `.jpeg`, `.webp`, `.svg`,
   `.ogg`, `.wav`, `.mp3`, `.ttf`, `.otf`, `.glb`, `.gltf`, `.obj`, `.dae`, or `.csv` must have a
   sibling `<file>.import`. A `.csv` without `.csv.import` means the editor has not imported the
   translation yet (`import_assets` or manual editor open is needed).
5. Inspect every `.import` sidecar: each `res://.import/<name>` reference must point at an existing
   compiled cache file in the project `.import/` or workspace `.import/` folder. These are the files
   that must be packaged.
6. List every missing target/sidecar/cache file with its referencing file. Fix them or report them
   as validation errors.

Literal `res://` checks cover extension targets (`extends "res://..."`, extension install paths) but
cannot prove that a script parses or loads against the current game build. Use the editor and the
runtime check below for that.

To validate every own mod in a workspace, repeat these steps for each real directory directly under
`mods-unpacked/` that has a `manifest.json`; skip dependency symlinks/junctions and dot directories.
Continue after a failure and treat any nonzero child result as failure. The scripts do this with
`--all [workspace]` (`-All` in PowerShell).

## `build_mod`

1. Read `namespace` and `name` from `manifest.json`; the mod id is `namespace-name`. Confirm the
   mod folder is named exactly that.
2. Create a temporary staging folder containing `mods-unpacked/`, and copy the whole mod folder to
   `staging/mods-unpacked/<id>/` (this includes the mod's `.import` sidecars and any
   `.translation` files). **Exclude workspace metadata files named `.brotato-*`** — in particular
   the per-mod `.brotato-playtest.json` recipe. They are not part of the shipped mod.
3. For each `.import` sidecar in the mod folder, collect the filenames in every
   `res://.import/<name>` reference. For each unique name, find the compiled cache file in
   `<project>/.import/<name>` or `<workspace>/.import/<name>` and copy it to
   `staging/.import/<name>`. If any is missing, stop: open the project in the editor to regenerate
   the import cache, or run the import scan first.
4. Zip the **contents** of the staging folder so the zip root contains `mods-unpacked/<id>/…` and
   (if needed) `.import/…`. Do not zip the staging folder itself. Use a zip tool that writes forward
   slash (`/`) entry paths (7-Zip and `zip` do; inspect the archive entries before shipping).
   Exclude dependency mods and vanilla files.
5. Re-open the zip and verify:
   - `mods-unpacked/<id>/manifest.json` and `mods-unpacked/<id>/mod_main.gd` exist;
   - no `.brotato-*` metadata file was copied into the zip;
   - every compiled cache name collected in step 3 exists as `.import/<name>`;
   - every entry is either under `mods-unpacked/<id>/` or `.import/`.
6. Leave the verified zip in `dist/<id>.zip` or the chosen output folder.
7. To build every own mod, repeat steps 1-6 for each real directory directly under
   `mods-unpacked/` with a `manifest.json`; skip dependency links and dot directories. The scripts
   support `--all [workspace]` (`-All` in PowerShell).

## `launch_test`

1. Ensure `<project>/steam_appid.txt` exists and contains only `1942280`. Without it, Steam's
   `restartAppIfNecessary` may relaunch the **installed** game (and write to the real profile).
2. Create an isolated user-data root, for example `<workspace>/.tools/test-user`.
3. Create a profile settings file for every user id you may run under:
   - take SteamID64 values from `<Steam>/config/loginusers.vdf`;
   - also take any existing directory names under the real `Brotato` user-data folder;
   - always include the fallback id `user`.
   Paths:
   - Windows/Linux: `<isolated>/Brotato/<id>/settings.json`
   - macOS: `<isolated>/Library/Application Support/Brotato/<id>/settings.json`

   Write:

   ```json
   {"current_profile_id":0,"settings":{"fullscreen":false,"volume":{"ambient":0.1,"master":0.1,"music":0.1,"sound":0.1}}}
   ```
4. For multi-mod selection, write `<isolated>/Brotato/mod_user_profiles.json` (macOS:
   `<isolated>/Library/Application Support/Brotato/mod_user_profiles.json`). It must contain every
   mod folder under `mods-unpacked/` and the desired `is_active` flag:

   ```json
   {
     "current_profile": "default",
     "profiles": {
       "default": {
         "mod_list": {
           "MyName-ModA": {"is_active": true, "current_config": "default"},
           "MyName-ModB": {"is_active": false},
           "MyName-Dependency": {"is_active": true, "current_config": "default"}
         }
       }
     }
   }
   ```

   - Isolated target: active = the target plus its **required** dependency closure (do not include
     optional dependencies unless you want them for this run).
   - All mods: active = every directory under `mods-unpacked/`.
   - Known required dependencies and active/inactive state can be derived from each
     `manifest.json` `dependencies` array. The launch scripts do this automatically.
   - The directory list must include every mod folder, including inactive ones; omitting one from
     the profile makes ModLoader merge it back in as active.
   - To target one mod's helper, set `BROTATO_SMOKE_TEST_MOD`, `BROTATO_PLAYTEST_MOD`, or
     `BROTATO_PROGRESS_TEST_MOD` to its id; the helper examples skip when their `mod_id` differs.
     Without it, every active helper may run.
   - For an isolated target run (not all-mods), you can also suppress unrelated manifests/configs by
     adding every non-active mod id to the temporary `disabled_mods` array in the recovered
     project's `addons/mod_loader/options/profiles/editor.tres` for the duration of the launch,
     then restoring the original file. This is what `launch_test` does; it avoids moving or disabling
     your mod folders. Do not do this concurrently with an editor session. When the options profile
     is missing, fall back to the user-profile-only isolation and expect unrelated-mod config logs.
   - For a fresh isolated profile, delete `<isolated>/Brotato` (macOS:
     `<isolated>/Library/Application Support/Brotato`) before recreating settings and profiles. Never
     delete or modify the real user-data directory. Use this for deterministic challenge-chain
     tests.

5. Launch the GodotSteam editor executable from the project working directory with the user-data
   environment variable pointed at `<isolated>`. Restore the environment for your own shell after
   the launch (or launch from a temporary shell).

   Windows PowerShell example:

   ```powershell
   $isolated = Join-Path $PWD '.tools\test-user'
   # create <isolated>\Brotato\<id>\settings.json for each id first
   $old = $env:APPDATA
   $env:APPDATA = $isolated
   Push-Location .game
   try {
     & "..\.tools\godotsteam\godotsteam.36.editor.windows.64.exe" --path . --no-window
   } finally {
     Pop-Location
     $env:APPDATA = $old
   }
   ```

   Use the actual editor path for your install.

   POSIX shape (run from the project directory so `steam_appid.txt` is in the working directory):

   ```sh
   root="$PWD"
   ( cd .game && XDG_DATA_HOME="$root/.tools/test-user" \
       "$root/.tools/godotsteam/godotsteam.36.editor.linux.64" --path . --no-window )
   # macOS uses HOME="$root/.tools/test-user" instead of XDG_DATA_HOME.
   ```

6. `--no-window` works once the isolated settings have `fullscreen: false`; otherwise the recovered
   game applies the saved fullscreen setting. The isolated logs are written under
   `<isolated>/Brotato/logs/` (macOS: `<isolated>/Library/Application Support/Brotato/logs/`), not
   `%APPDATA%\Brotato`.
7. For a content smoke check, either add your own lookup logging or use the example helper
   `references/examples/smoke_test.gd` with the environment variables
   `BROTATO_SMOKE_TEST=1`, `BROTATO_SMOKE_TEST_OUT=<json file>`, and (for a target in an active
   multi-mod set) `BROTATO_SMOKE_TEST_MOD=<ModId>`. The intended result is a JSON object with
   `"ok": true`. Inspect the helper before copying it; a manual equivalent is to launch in the
   isolated profile and use the Debugger/DebugService or temporary lookup prints to confirm your
   items, weapons, characters, and content set are present and unlocked.
8. For a gameplay playtest, copy `references/examples/playtest.gd` next to `mod_main.gd` and add the
   `BROTATO_PLAYTEST` hook from `references/test-automation.md`. For a targeted mod, read its
   `mods-unpacked/<ModId>/.brotato-playtest.json` and use non-empty `character`, optional
   `items`/`weapons` arrays, and optional `seconds` (default 12). Set:
   - `BROTATO_PLAYTEST=1` and `BROTATO_PLAYTEST_OUT=<json file>`;
   - `BROTATO_PLAYTEST_SECONDS=<seconds>` from `--playtest-seconds` if given, else an inherited
     environment value, else the recipe, else 12;
   - `BROTATO_PLAYTEST_CHARACTER`, `BROTATO_PLAYTEST_ITEMS` (comma-separated ids), and
     `BROTATO_PLAYTEST_WEAPONS` (comma-separated ids) from the recipe only when the corresponding
     environment variable is not already set;
   - `BROTATO_PLAYTEST_MOD=<ModId>` so only the target helper runs.

   Launch as above. The helper starts a real run, waits, writes the result, and quits. Require
   `"ok": true` in the JSON, then inspect the current `godot.log` and `modloader.log` under the
   isolated log directory for lines starting with `SCRIPT ERROR:`, `Parse Error:`, `ERROR:`,
   `FATAL`, and for modloader error-level lines. Ignore shutdown-only
   `Condition "_first != nullptr"` and engine cleanup lines. Without the helper hook the game waits
   for the timeout and no result file is written. The result now includes `starting_inventory`
   (item/weapon counts after the automatic kit, before extra test gear); use it to check that
   automatic starting effects granted the expected gear.
9. For a progress/challenge check, copy `references/examples/progress_test.gd` next to
   `mod_main.gd` and add the `BROTATO_PROGRESS_TEST` hook. Read `.brotato-playtest.json`'s optional
   `challenges`, `expected_starting_items`, and `expected_starting_weapons` arrays (plus
   `character`). Set:
   - `BROTATO_PROGRESS_TEST=1` and `BROTATO_PROGRESS_TEST_OUT=<json file>`;
   - `BROTATO_PROGRESS_TEST_CHARACTER` from the recipe/character;
   - `BROTATO_PROGRESS_TEST_CHALLENGES` from the recipe if non-empty; otherwise the helper derives
     `chal_<character id without character_>`;
   - `BROTATO_PROGRESS_TEST_EXPECTED_ITEMS` and `..._EXPECTED_WEAPONS` from the recipe; use the
     literal `__BROTATO_EMPTY__` when an explicit empty array means "assert none" (or if your shell
     can pass an empty environment value, the helper also treats that as empty);
   - `BROTATO_PROGRESS_TEST_MOD=<ModId>` for a targeted helper.

   For a deterministic chain test, clear the isolated profile's game data first as described above,
   launch, and require `"ok": true`. Inspect `challenges` (completion, `already_completed`, reward
   type/id/unlocked) and `starting_inventory` (items/weapons and missing/extra counts). The helper
   uses `ChallengeService.complete_challenge(hash, false)`, verifies reward ids against the matching
   `ProgressData.*_unlocked` lists, and reports cascaded challenge completions. It does not start a
   live wave; use the playtest for runtime behavior.

## `import_assets`

1. Find every `*.csv` under the project and `<workspace>/mods-unpacked/`.
2. Open the project in the editor normally:
   `<godot> --path <project> --editor` (optionally `--no-window` if your platform supports it).
3. Keep the editor open while it scans. Do **not** use `--editor --quit` for the first scan; it
   exits before the CSV imports finish.
4. For each CSV, wait until its `<name>.csv.import` sidecar exists and every `.translation` file in
   its `dest_files` list exists next to it. Once all of them exist, close the editor.
5. If some are still missing, leave the editor open longer or check the Godot file-system scan/
   errors; do not delete the CSV.
