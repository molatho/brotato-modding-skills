---
name: brotato-test-and-publish
description: Test, package, and publish a Brotato mod — validate the manifest and mod references, build and verify the zip, run the recovered project in an isolated profile with a runtime smoke test, import CSVs, test the packaged Workshop loop, read modloader.log/godot.log, and upload. Use when packaging a mod, debugging why it does not load, verifying content or extension targets, or publishing to Steam Workshop.
---

# Brotato Test & Publish

Test the mod the way players will run it, then publish it. The editor loop hides zip-layout and
`.import` bugs; an un-isolated launch can write to the real save profile.

**No-trust fallback:** if the user or environment won't run scripts from this repository, follow
the manual validation, zip, launch, import, and smoke-check steps in `scripts/README.md` instead of
the helper scripts in `scripts/`.

## When to use

- The mod must be tested as players will run it.
- "Why isn't my mod loading?" / "How do I publish?"
- A release needs a go/no-go check.
- You need a runtime proof that content was found/unlocked, or CSVs need importing.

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
```

`--project`/`-Project` is optional; the script looks for a sibling `.game` or a parent
`project.godot`. Finish the static list in `references/checklist.md`. A static pass cannot prove
that extension scripts parse or load against the current game build — the editor and runtime
smoke test cover that.

### 2. Build the zip

Use the builder instead of zipping by hand:

```bash
python  scripts/build_mod.py <mod-folder> --project <recovered project>
powershell -ExecutionPolicy Bypass -File scripts/build_mod.ps1 <mod-folder> -Project <project>
bash scripts/build_mod.sh <mod-folder> --project <recovered project>
```

It writes `<dist>/<namespace>-<name>.zip` (default `dist/` next to the `mods-unpacked` root, or
pass `--out <folder>` / `-Out <folder>`), copies every mod file under
`mods-unpacked/<namespace>-<name>/`, adds only the compiled `.import/` cache files referenced by
the mod's `.import` sidecars (from the project cache or the workspace `.import` staging folder),
then re-opens the zip and verifies the layout and import entries. It does not include dependency
mods or vanilla files. With the workspace layout, `stage-imports` can be used first if you want
the validated cache assembled in `<workspace>/.import/`; the builder accepts either location.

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
`fullscreen=false`, and starts the recovered project. `--no-window` then works instead of being
overridden by a saved fullscreen setting. Isolated logs are under
`<workspace>/.tools/test-user/Brotato/<steamid>/logs/`.

Do **not** use `--editor --quit` for the first translation import; Godot 3.6 aborts the scan and no
`.translation` files are written. `import_assets` opens the editor and polls each CSV's
`.csv.import` sidecar until its `dest_files` exist, then closes it (or use `--keep-open`). See
`references/test-automation.md` for flag details and limitations.

**Runtime smoke test.** Copy `references/examples/smoke_test.gd` next to `mod_main.gd` and add the
guarded child snippet from `references/test-automation.md` (only active when
`BROTATO_SMOKE_TEST=1`). It waits for deferred content registration, checks configured item,
weapon, character and content-set IDs against the live services and unlock arrays, writes
`.tools/test-results/smoke_test.json`, and quits. Run it with:

```bash
python scripts/launch_test.py <workspace> --smoke --no-window
```

Exit 0 requires `"ok": true`; a missing result, timeout, or any failed check exits 1.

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

Launch from Steam and read `%APPDATA%\Brotato\logs\modloader.log`:

```
SUCCESS ModLoader:File: MyMod.zip loaded.
INFO    ModLoader:Loader: Initializing -> MyName-MyMod
INFO    ModLoader:ScriptExtension: Installing script extension: res://… <- res://mods-unpacked/MyName-MyMod/extensions/…
```

No `FATAL`/`ERROR` from `ModLoader:*`; check `godot.log` for script-parse errors in your files.

### 5. Runtime verification

- Always start a **fresh run** after changing the mod set.
- Use the isolated launch/smoke test above; if you launch manually, enable
  `DebugService → Disable Saving` first.
- Content is reachable via DebugService (`Add All Items` / `Add All Weapons`, `Debug Items` /
  `Debug Weapons`) and the smoke result.
- Settings file created with your defaults (if config is used); config paths are under the active
  user profile (isolated during test runs).
- Run the full `references/checklist.md`.

### 6. Publish

1. Steam account must have spent ≥ $5.
2. Switch Brotato to the **`modding` branch** (Steam → Properties → Betas).
3. Use the bundled `GodotWorkshopUtility.exe` to upload the zip (creates/updates the workshop item).
4. Declare dependencies on the workshop page, not in the zip.
5. Recommend starting a fresh run after subscribing.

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
| packaged run writes real saves | editor loop only; test `--smoke` in the isolated profile first |
| crash continuing a run | fresh run after changing mods |
| settings tab missing | ModOptions not ready when registering; try both mod ids |

## Logs and flags

- Isolated test logs: `<workspace>/.tools/test-user/Brotato/<steamid>/logs/` (macOS path uses
  `Library/Application Support`).
- Real-profile logs: `%APPDATA%\Brotato\logs\modloader.log`, `%APPDATA%\Brotato\logs\godot.log`.
- Flags: `--no-window` (with an isolated profile), `--mods-path=<dir>`, `--configs-path=<dir>`,
  `--disable-mods`, `-v`/`-vv`/`-vvv`, `--log-ignore=<a,b>`.

## References

- `references/checklist.md` — full static / runtime / publish-readiness checklist.
- `references/troubleshooting.md` — failure mode → log line → fix table and launch flags.
- `references/test-automation.md` — isolated launch, smoke test, translation import details.
- `references/examples/smoke_test.gd` — runtime smoke helper to copy into the mod.
- `scripts/validate_manifest.{py,ps1,sh}` — manifest validators.
- `scripts/validate_mod.{py,ps1,sh}` — res://, extension target, asset/CSV sidecar, import-cache checks.
- `scripts/build_mod.{py,ps1,sh}` — zip builder with layout/import verification.
- `scripts/launch_test.{py,ps1,sh}` — isolated test launcher.
- `scripts/import_assets.{py,ps1,sh}` — editor scan / translation importer.
