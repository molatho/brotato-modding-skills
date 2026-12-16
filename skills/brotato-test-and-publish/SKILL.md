---
name: brotato-test-and-publish
description: Test and package one or more Brotato mods — validate manifests and mod references, build and verify zips for one mod or every own mod, run the recovered project in an isolated profile with content smoke, gameplay playtest, and progression/challenge test modes, reset a fresh isolated profile, select one mod (isolated target plus its required dependencies) or all mods at once, suppress unrelated-mod scanning for target tests, load per-mod test recipes, import CSVs, test the packaged Workshop loop, and read modloader.log/godot.log. Use when packaging a mod, debugging why it does not load, testing challenge rewards or starting loadouts, testing several mods in one workspace, verifying content or extension targets, or reproducing a crash that only happens in a live run. Use brotato-publish for the actual Workshop upload.
---

# Brotato Test & Publish

Test the mod the way players will run it, then publish it. The editor loop hides zip-layout and
`.import` bugs; an un-isolated launch can write to the real save profile.

Porting an existing mod? Start with the `brotato-porting` skill for the source/target inventory,
dependency unbundling, content-registration migration, and runtime API fixes; then use this skill
for validation, content smoke, gameplay playtests, and packaging.

**No-trust fallback:** if the user or environment won't run scripts from this repository, follow
the manual validation, zip, launch, import, content-smoke, gameplay-playtest, and progress steps in
`scripts/README.md` instead of the helper scripts in `scripts/`.

## When to use

- The mod must be tested as players will run it.
- "Why isn't my mod loading?" / "How do I publish?"
- A release needs a go/no-go check.
- You need a runtime proof that content was found/unlocked, that challenge rewards/starting kits
  apply, or CSVs need importing.
- A run crashes or logs errors only when summons, clones, projectiles, animations, or item triggers execute.
- The workspace has several mods and you need to test one mod in isolation or all of them together.
- An isolated target test is noisy because unrelated mods' configs/logs still run.

## Workflow

### 1. Static validation

Validate the manifest (all three variants return 0 = OK, 1 = errors):

```bash
python  scripts/validate_manifest.py <mod-folder>
powershell -ExecutionPolicy Bypass -File scripts/validate_manifest.ps1 <mod-folder>
pwsh -File scripts/validate_manifest.ps1 <mod-folder>
bash scripts/validate_manifest.sh <mod-folder>
```

Then run the mod-level checks (res:// references and extension targets, translation/asset
`.import` sidecars, and import-cache entries). This deliberately does not repeat the manifest
rules:

```bash
python  scripts/validate_mod.py <mod-folder> --project <recovered project>
powershell -ExecutionPolicy Bypass -File scripts/validate_mod.ps1 <mod-folder> -Project <project>
bash scripts/validate_mod.sh <mod-folder> --project <recovered project>

# every own mod in the workspace
python  scripts/validate_mod.py --all <workspace> --project <recovered project>
powershell -ExecutionPolicy Bypass -File scripts/validate_mod.ps1 -All <workspace> -Project <project>
bash scripts/validate_mod.sh --all <workspace> --project <recovered project>
```

`--project`/`-Project` is optional; the script looks for a sibling `.game` or a parent
`project.godot`. To validate every own mod in a workspace (real folders under `mods-unpacked/`,
dependency links skipped), add `--all <workspace>` (`-All` in PowerShell) to `validate_mod`; each
mod is checked independently and any failure makes the command exit 1. Finish the static list in
`references/checklist.md`. A static pass cannot prove that extension scripts parse or load against
the current game build — the editor and the smoke/playtest runs cover that.

### 2. Build the zip

Use the builder instead of zipping by hand:

```bash
python  scripts/build_mod.py <mod-folder> --project <recovered project>
powershell -ExecutionPolicy Bypass -File scripts/build_mod.ps1 <mod-folder> -Project <project>
bash scripts/build_mod.sh <mod-folder> --project <recovered project>

# every own mod in the workspace
python  scripts/build_mod.py --all <workspace> --project <recovered project>
powershell -ExecutionPolicy Bypass -File scripts/build_mod.ps1 -All <workspace> -Project <project>
bash scripts/build_mod.sh --all <workspace> --project <recovered project>
```

It writes `<dist>/<namespace>-<name>.zip` (default `dist/` next to the `mods-unpacked` root, or
pass `--out <folder>` / `-Out <folder>`), copies every mod file under
`mods-unpacked/<namespace>-<name>/` except workspace metadata files named `.brotato-*` (such as
the per-mod playtest recipe), adds only the compiled `.import/` cache files referenced by
the mod's `.import` sidecars (from the project cache or the workspace `.import` staging folder),
then re-opens the zip and verifies the layout and import entries. It does not include dependency
mods, vanilla files, or `.brotato-*` workspace metadata. With the workspace layout,
`stage-imports` can be used first if you want the validated cache assembled in
`<workspace>/.import/`; the builder accepts either location. Add `--all <workspace>` (`-All` in
PowerShell) to build every own mod under `mods-unpacked/` into the output folder; all zips are
built and verified independently.

### 3. Editor-loop automation

The helpers in `scripts/` isolate the test profile and run the recovered project:

```bash
# isolated test launch (add --no-window to run without a window)
python  scripts/launch_test.py <workspace> [--no-window]
powershell -ExecutionPolicy Bypass -File scripts/launch_test.ps1 <workspace> [-NoWindow]
bash scripts/launch_test.sh <workspace> [--no-window]

# open the editor and wait for CSV translation import
python  scripts/import_assets.py <workspace> [--no-window]
powershell -ExecutionPolicy Bypass -File scripts/import_assets.ps1 <workspace> [-NoWindow]
bash scripts/import_assets.sh <workspace> [--no-window]
```

`launch_test` creates/uses `<project>/steam_appid.txt` (required: without it Steam's
`restartAppIfNecessary` relaunches the **installed** game and writes to the real profile), points
the user-data root at `<workspace>/.tools/test-user`, pre-creates profiles with
`fullscreen=false` and volume `0.1` on all four channels, and starts the recovered project.
`--no-window` then works instead of being overridden by a saved fullscreen setting. Isolated logs
are under `<workspace>/.tools/test-user/Brotato/logs/` (macOS:
`<workspace>/.tools/test-user/Library/Application Support/Brotato/logs/`).

**Multi-mod selection.** `launch_test` writes an isolated ModLoader user profile from the mods in
`mods-unpacked/`:

- `--mod <ModId>` (PowerShell `-Mod`, Bash `--mod`): enable only that mod plus its **required**
  dependency closure; optional dependencies stay off. Its
  `mods-unpacked/<ModId>/.brotato-playtest.json` recipe is used for smoke/playtest/progress
  defaults, and `BROTATO_SMOKE_TEST_MOD` / `BROTATO_PLAYTEST_MOD` / `BROTATO_PROGRESS_TEST_MOD` make
  other helper examples no-ops. The launcher also temporarily adds the non-active mods to the
  ModLoader editor options profile's `disabled_mods` list (restored after the run), so unrelated
  manifests/configs are skipped instead of logging on every target test.
- `--all-mods` (PowerShell `-AllMods`, Bash `--all-mods`): enable every mod under
  `mods-unpacked/`. Combine with `--mod <ModId>` to keep that mod's recipe/scenario while loading
  all mods for integration. Without `--mod`, all mods load and no per-mod recipe is selected.
- `--fresh-profile` (PowerShell `-FreshProfile`, Bash `--fresh-profile`): delete the isolated
  profile's game data before launch; never the real profile. Use it for challenge-chain tests.

Without any selector, all mods are active (the previous behavior). A target mod with a missing
required dependency is an error. Use `brotato-workspace`'s `mods list` to find ids. The temporary
ModLoader options edit touches only the recovered project's
`addons/mod_loader/options/profiles/editor.tres`; avoid running it concurrently with an editor
session on that project.

Do **not** use `--editor --quit` for the first translation import; Godot 3.6 aborts the scan and no
`.translation` files are written. `import_assets` opens the editor and polls each CSV's
`.csv.import` sidecar until its `dest_files` exist, then closes it (or use `--keep-open`). See
`references/test-automation.md` for flag details and limitations.

**Content smoke test.** Copy `references/examples/smoke_test.gd` next to `mod_main.gd` and add the
guarded child snippet from `references/test-automation.md` (only active when
`BROTATO_SMOKE_TEST=1`). It waits for deferred content registration, checks configured item,
weapon, character and content-set IDs against the live services and unlock arrays, writes
`.tools/test-results/smoke_test.json`, and quits. For a multi-mod workspace, add `--mod <ModId>`
so the target and its required dependencies are the active set. Run it with:

```bash
python  scripts/launch_test.py <workspace> --mod <ModId> --smoke --no-window
powershell -ExecutionPolicy Bypass -File scripts/launch_test.ps1 <workspace> -Mod <ModId> -Smoke -NoWindow
bash    scripts/launch_test.sh <workspace> --mod <ModId> --smoke --no-window
```

Exit 0 requires `"ok": true`; a missing result, timeout, or any failed check exits 1. This proves
registration/unlock state only; it does not start a run.

**Gameplay playtest.** Copy `references/examples/playtest.gd` next to `mod_main.gd` and add the
`BROTATO_PLAYTEST` hook from `references/test-automation.md`. It loads a character and optional
items/weapons, starts a real run, plays for the recipe/CLI duration, writes
`.tools/test-results/playtest.json`, and quits. The launcher scans the run's `godot.log` and
`modloader.log` for runtime errors and ignores known shutdown-only engine noise. Run it with:

```bash
python  scripts/launch_test.py <workspace> --mod <ModId> --playtest --no-window
powershell -ExecutionPolicy Bypass -File scripts/launch_test.ps1 <workspace> -Mod <ModId> -Playtest -NoWindow
bash    scripts/launch_test.sh <workspace> --mod <ModId> --playtest --no-window
```

With `--mod`, the scenario comes from
`mods-unpacked/<ModId>/.brotato-playtest.json` (`character`, optional `items`/`weapons`, optional
`seconds`); explicit environment variables override recipe character/items/weapons, and for
seconds the order is `--playtest-seconds` > inherited environment > recipe > 12. Without a recipe,
the helper's own defaults/env apply
(with a warning). Add `--all-mods` to keep the target scenario while loading every workspace mod.
Exit 0 requires `"ok": true`, a completed run, and no unignored error lines. A passing content
smoke is not runtime proof. The playtest result also includes `starting_inventory` captured after
`RunData.add_starting_items_and_weapons()` and before extra test items/weapons; the helper adds all
of `character.starting_weapons` as a test shortcut.

**Progress test.** For challenges, rewards, and automatic starting kits, copy
`references/examples/progress_test.gd` next to `mod_main.gd` and add the `BROTATO_PROGRESS_TEST`
hook from `references/test-automation.md`. The helper completes the configured challenge ids with
`ChallengeService.complete_challenge(hash, false)`, checks each reward against
`ProgressData.*_unlocked`, verifies cascaded challenge rewards, and compares the post-automatic
starting inventory with optional `expected_starting_items` / `expected_starting_weapons` recipe
arrays. Run it with a clean isolated save:

```bash
python  scripts/launch_test.py <workspace> --mod <ModId> --progress --fresh-profile --no-window
powershell -ExecutionPolicy Bypass -File scripts/launch_test.ps1 <workspace> -Mod <ModId> -Progress -FreshProfile -NoWindow
bash    scripts/launch_test.sh <workspace> --mod <ModId> --progress --fresh-profile --no-window
```

If `challenges` is omitted in the recipe, the helper derives `chal_<character id>` and fails when
the challenge is missing. A challenge already complete fails the run, so `--fresh-profile` is the
reliable chain check. `expected_starting_items` duplicates express counts; an explicit empty expected
array asserts none. The result `ok` requires found challenges, a completion, all checked rewards
unlocked, and the expected inventory. It does not start a live wave; use `--playtest` for runtime
paths. See `references/test-automation.md` for the result shape and all flags.

### 4. Test in the packaged loop

Copy the built zip into a **subscribed** workshop folder:

```
<steam>/steamapps/workshop/content/1942280/<publishedfileid>/anything.zip
```

The loader only mounts folders whose name parses to a subscribed id — a folder named `test` is
skipped. Publish once (unlisted is fine), subscribe, then overwrite that folder's zip on each build.
Dependencies fetched into `.deps/` (see `brotato-workspace`) are **editor-only**: the Steam build
loads subscribed Workshop items, so subscribe to the dependency mods for packaged testing and never
bundle them in your zip.

The Steam build uses the Steam Workshop path. While that path is enabled it does not load
`mods_unpacked` or a local `<install>\mods` directory. For a pre-publish test, put the zip in any
already-subscribed Workshop item folder and remove it afterwards; the loader mounts every zip in a
subscribed folder. That is a test shortcut, not a distribution method.

Launch from Steam and read `%APPDATA%\Brotato\logs\modloader.log`:

```
SUCCESS ModLoader:File: MyMod.zip loaded.
INFO    ModLoader:Loader: Initializing -> MyName-MyMod
INFO    ModLoader:ScriptExtension: Installing script extension: res://… <- res://mods-unpacked/MyName-MyMod/extensions/…
```

No `FATAL`/`ERROR` from `ModLoader:*`; check `godot.log` for script-parse errors in your files.

### 5. Runtime verification

- Always start a **fresh run** after changing the mod set.
- Use the isolated launcher above (`--smoke` for content registration, `--progress` for challenge
  rewards/starting kits, `--playtest` for a live run); use `--mod` for a target mod and its required
  closure, or `--all-mods` for integration. If you launch manually, enable
  `DebugService → Disable Saving` first.
- A passing content smoke does not prove a run works. Run the playtest with the custom
  character/items/weapons that trigger the changed runtime code, and inspect both logs. Use
  `--progress --fresh-profile` when the changed code is a challenge/starting-kit chain.
- Content is reachable via DebugService (`Add All Items` / `Add All Weapons`, `Debug Items` /
  `Debug Weapons`) and the smoke result.
- Settings file created with your defaults (if config is used); config paths are under the active
  user profile (isolated during test runs).
- Run the full `references/checklist.md`.

### 6. Publish — hand off to `brotato-publish`

This skill stops at a validated build and the packaged-loop check. Use the dedicated
`brotato-publish` skill for the upload:

- `publish_mod` preflight, `--new --upload` for a first Workshop item, `--upload` to update, and
  `--record <id>` after an official-GUI upload;
- per-mod `.brotato-publish.json` bookkeeping (item id, preview, visibility, tags, last
  version/date/zip);
- the headless GodotSteam uploader and the official `GodotWorkshopUtility.exe` / Steam
  `modding`-branch fallback.

Declare dependencies on the Steam Workshop page, not in the zip, and subscribe to them for the
packaged test.

## Troubleshooting

Use `references/troubleshooting.md` (failure mode → log line → fix). Quick hits:

| Symptom | Fix |
|---|---|
| zip does nothing | root must contain `mods-unpacked/<id>/…`; build with `build_mod` |
| folder not loaded | name must be a subscribed workshop id |
| content never appears | use `ItemSetData` + `UpdateData`, then invalidate / refresh / add-unlocked / init pool |
| missing textures | `.import` entries not in the zip; run `build_mod` |
| CSV translations missing | use `import_assets`; do not rely on `--editor --quit` |
| editor launch restarts the real game | missing `steam_appid.txt`; use `launch_test` |
| packaged run writes real saves | editor loop only; test `--smoke` / `--playtest` in the isolated profile first |
| content smoke passes but a live run logs errors | run a `--playtest` that includes the custom character/items/weapons; fix the runtime path and rerun both modes |
| playtest has no result | add the `BROTATO_PLAYTEST` hook, or fix the configured character/item/weapon ids |
| `--mod` rejected as unknown | the id is the folder name; list workspace mods with `brotato-workspace`'s `mods list` |
| isolated run fails on missing dependencies | run `deps sync` / ensure the target's required deps are present, or use `deps add`; optional deps are not loaded |
| playtest ignores the per-mod recipe | the recipe is used only with `--mod` and `--playtest`; explicit environment variables override character/items/weapons and `--playtest-seconds` overrides seconds |
| all-mods run does not execute a helper | target mod helpers require `--mod <ModId>`; the examples check `BROTATO_*_TEST_MOD` and skip when another mod is targeted |
| playtest log scan reports only `Condition "_first != nullptr"` / `MemoryPool` lines | these are engine shutdown noise; the launcher ignores them, so look for the remaining error lines |
| Steam build ignores `mods_unpacked` or local mods | its Steam Workshop path is enabled; test zips in a subscribed Workshop folder |
| crash continuing a run | fresh run after changing mods |
| settings tab missing | ModOptions not ready when registering; try both mod ids |

## Logs and flags

- Isolated test logs: `<workspace>/.tools/test-user/Brotato/logs/` (macOS path uses
  `Library/Application Support`).
- Real-profile logs: `%APPDATA%\Brotato\logs\modloader.log`, `%APPDATA%\Brotato\logs\godot.log`.
- Launcher modes: `--smoke` (content registration) and `--playtest` (live run with log scan);
  `--playtest-seconds` changes the run duration. `--mod <ModId>` isolates the target plus its
  required dependency closure and reads its `.brotato-playtest.json`; `--all-mods` loads every
  workspace mod. Details are in `references/test-automation.md`.
- Godot flags: `--no-window` (with an isolated profile), `--mods-path=<dir>`, `--configs-path=<dir>`,
  `--disable-mods`, `-v`/`-vv`/`-vvv`, `--log-ignore=<a,b>`.

## References

- `references/checklist.md` — full static / runtime / publish-readiness checklist.
- `references/troubleshooting.md` — failure mode → log line → fix table and launch flags.
- `references/test-automation.md` — isolated launch, content smoke and gameplay playtest details,
  and translation import.
- `references/examples/README.md` — both test helpers at a glance.
- `references/examples/smoke_test.gd` — content-smoke helper to copy into the mod.
- `references/examples/playtest.gd` — gameplay-playtest helper to copy into the mod.
- `scripts/validate_manifest.{py,ps1,sh}` — manifest validators.
- `scripts/validate_mod.{py,ps1,sh}` — res://, extension target, asset/CSV sidecar, import-cache checks.
- `scripts/build_mod.{py,ps1,sh}` — zip builder with layout/import verification.
- `scripts/launch_test.{py,ps1,sh}` — isolated test launcher with target/all-mods selection and recipe loading.
- `scripts/import_assets.{py,ps1,sh}` — editor scan / translation importer.
