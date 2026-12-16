---
name: brotato-publish
description: Publish a built Brotato mod to the Steam Workshop — validate the release zip and preview, manage per-mod publication metadata/bookkeeping, create or update Workshop items through a headless GodotSteam uploader while preserving an existing Workshop title, scaffold a manual WORKSHOP.md page copy, record item IDs, and handle the official GodotWorkshopUtility and Steam modding-branch fallback. Use after brotato-test-and-publish has built and tested a zip, when uploading a release, updating an existing Workshop item, preparing the page description/change notes, recording a Workshop item ID, or checking publication readiness.
---

# Brotato Publish

Publish an already built and tested mod zip. The upload path is automated through the same Steam
Workshop API sequence the official `GodotWorkshopUtility.exe` uses, but runs headless with the
workspace's pinned GodotSteam editor. Steam must be running and logged in.

If the user will not execute scripts from this repository, follow the manual steps in
`scripts/README.md`.

## Preconditions

- A validated, tested build exists (`dist/<ModId>.zip` by default). Build/test with the
  `brotato-test-and-publish` skill first; this skill does not rebuild the zip.
- The workspace has the GodotSteam editor under `.tools/godotsteam/` (from `brotato-mod-setup`), or
  pass `--godot` / `-Godot`. No Steam branch switch is required for the helper's headless uploader.
- Steam is running and logged in. The uploader does not read or store credentials.
- For the first upload of a mod, the Workshop item does not exist yet; `--new` creates it and records
  its id. Later uploads use that id.

## Workflow

### 1. Prepare the metadata

Create `<mod-folder>/.brotato-publish.json` yourself, let `brotato-workspace`'s `mods new` scaffold
it, or let a successful `--upload`/`--record` create it. A typical file:

```json
{
  "workshop_id": "",
  "preview": "docs/mods/MyName-CoolThing/preview.png",
  "visibility": "private",
  "tags": ["Characters"],
  "last_published_version": "",
  "last_published_at": "",
  "last_published_zip": ""
}
```

- `workshop_id` — empty until first upload/record.
- `preview` — optional `.png`/`.jpg`/`.jpeg`, non-empty and <=1,000,000 bytes. Workspace-relative or
  absolute.
- `visibility` — optional `public`, `friends`, `private`, or `unlisted`. Empty/omitted leaves the
  current visibility unchanged (a new item defaults to private on Steam).
- `tags` — optional array of Brotato Workshop tags. Empty/omitted leaves tags unchanged.
- `last_published_*` — written after a successful helper upload; do not edit by hand unless you mean
  to.

The uploader sets the title to the mod id only for a new item or an empty existing title. For
updates it queries the Workshop item and retains an existing title, including one the author set on
the Steam page; if the query fails it skips the title write rather than risk overwriting it.
Description, change notes, screenshots, and extra images stay managed on the Steam Workshop page.

For the manual page copy, scaffold `docs/mods/<ModId>/WORKSHOP.md` with `--workshop-page`
(`-WorkshopPage`/`-Page` in PowerShell, `--workshop-page`/`--page` in Bash). It is a copy checklist
and is never overwritten or uploaded. It lists the helper-managed values and the manual fields:
title note, description, required/optional dependencies, change notes, and screenshots.

```bash
python  scripts/publish_mod.py <mod-folder> --workshop-page
powershell -ExecutionPolicy Bypass -File scripts/publish_mod.ps1 <mod-folder> -WorkshopPage
bash    scripts/publish_mod.sh <mod-folder> --workshop-page
```

The metadata file is excluded from release zips because it starts with `.brotato-`.

### 2. Preflight (no side effects)

Pick the first script variant that works, then run it without `--upload`:

```bash
python  scripts/publish_mod.py <mod-folder> --workspace <workspace> [--preview <image>]
powershell -ExecutionPolicy Bypass -File scripts/publish_mod.ps1 <mod-folder> -Workspace <workspace> [-Preview <image>]
bash    scripts/publish_mod.sh <mod-folder> --workspace <workspace> [--preview <image>]
```

This validates the manifest/folder, zip, preview, metadata values, and GodotSteam tool and prints
the planned Workshop item. Add `--new` when previewing a first upload.

### 3. First upload

Ask before creating the Workshop item. Then:

```bash
python  scripts/publish_mod.py <mod-folder> --workspace <workspace> --new --upload
powershell -ExecutionPolicy Bypass -File scripts/publish_mod.ps1 <mod-folder> -Workspace <workspace> -New -Upload
bash    scripts/publish_mod.sh <mod-folder> --workspace <workspace> --new --upload
```

The uploader creates the item, uploads the zip/preview/tags/visibility, and reports the new item id.
The helper records `workshop_id`, `last_published_version`, `last_published_at`, and
`last_published_zip` in `.brotato-publish.json`.

### 4. Update an existing item

```bash
python  scripts/publish_mod.py <mod-folder> --workspace <workspace> --upload
# optional overrides:
#   --preview <image> --visibility public --tags "Characters,Items" --workshop-id <id>
```

`--new` is refused when metadata already has a `workshop_id`; remove the id first to deliberately
create a new item. `--workshop-id <id>` overrides the metadata id for this upload and is recorded on
success. An existing Workshop title is preserved on update; the helper reports `title: existing
Workshop title retained` when it skips the title write.

### 5. Record an id from a manual upload

If the user uploads through the official `GodotWorkshopUtility.exe` GUI (or another tool), record the
result so later releases update the same item:

```bash
python  scripts/publish_mod.py <mod-folder> --record <workshop-id>
powershell -ExecutionPolicy Bypass -File scripts/publish_mod.ps1 <mod-folder> -Record <workshop-id>
bash    scripts/publish_mod.sh <mod-folder> --record <workshop-id>
```

`--record` validates the id, updates `.brotato-publish.json`, and exits without contacting Steam.

## Official utility and Steam branch

The official `GodotWorkshopUtility.exe` is a GUI application. Its upstream Godot 3 source has an
Upload button and no upload command-line mode; `--help` exposes only Godot engine options. The
`modding` Steam branch carries its depot, so switching branches is required to **install** it when
missing. If the executable is already present beside `steam_data.json`, it can be launched without
switching branches.

The helper's headless uploader uses the workspace GodotSteam executable and therefore requires
**no Steam branch switch**. Branch switching is not automated: it changes the Steam installation,
needs SteamCMD/Steam login, and can conflict with the running Steam client. If the official GUI is
wanted, switch to `modding` once in the Steam client UI; the helper can record its item id
afterwards. Details and source links: `references/workshop-publishing.md`.

## Limits and failure handling

- The helper does not build the zip, manage Workshop dependencies/descriptions/screenshots, or
  upload through SteamCMD. `WORKSHOP.md` is only a scaffold/checklist; the page fields are manual.
- The headless upload path and existing-title query are implemented against the GodotSteam 3.28 UGC
  API; the uploader's `check` action and a read-only UGC details query were verified. A real
  Workshop upload creates or changes a real item and is not exercised by the suite. Always run the
  prepare mode and inspect the planned item first.
- If creation succeeds but the content update fails, the helper still records the new
  `workshop_id`; rerun with `--upload`.
- If the result reports `needs_tos`, accept the Steam Workshop legal agreement in the Steam client
  and rerun. Steam error codes, preview limits, and recovery steps are in
  `references/workshop-publishing.md`.

## References

- `references/workshop-publishing.md` — metadata schema, official-utility findings, branch notes,
  mode examples, error recovery, and sources.
- `references/examples/README.md` — what the local headless uploader project is.
- `references/examples/workshop_uploader/` — Godot 3.6/GodotSteam uploader project staged by the
  helper.
- `scripts/README.md` — full manual fallback, including the official GUI and SteamCMD-free steps.
