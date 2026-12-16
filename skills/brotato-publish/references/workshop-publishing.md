# Steam Workshop publishing details

## What the helper automates

`publish_mod` is a thin orchestrator around a local headless GodotSteam project:

- validates the built mod zip and publish metadata;
- stages `references/examples/workshop_uploader/` under
  `<workspace>/.tools/publish-uploader/` and launches it with the pinned GodotSteam editor;
- uploads or updates the Workshop item through the same Steam UGC calls the official
  `GodotWorkshopUtility.exe` uses (`createItem`, `startItemUpdate`, `setItemTitle`,
  `setItemContent`, `setItemPreview`, `setItemTags`, `setItemVisibility`, `submitItemUpdate`);
- queries an existing item's title and preserves it; the mod id is used only for new items or an
  empty title;
- can scaffold `docs/mods/<ModId>/WORKSHOP.md` with `--workshop-page` for the manual page copy;
- records the returned Workshop item id, version, date, and zip path in the mod's
  `.brotato-publish.json`;
- never stores or reads Steam credentials; Steam must be running and logged in.

The ordinary test/build remains in `brotato-test-and-publish`; this skill starts from a built,
tested zip.

## Official GodotWorkshopUtility and the Steam branch

The official uploader is a GUI Godot application shipped beside `Brotato.exe`. Its upstream source
is <https://github.com/Blobfish-Games/godot-workshop-utility>; the Godot 3 source has an Upload
button, file/preview dialogs, and no upload command-line mode. Its `--help` output exposes only
Godot engine flags. Automating its GUI is not a stable interface.

The `modding` Steam branch carries the uploader depot, so switching to that branch is required to
**install** the official uploader when it is missing. On an install where
`GodotWorkshopUtility.exe` and `steam_data.json` are already present, the executable can be launched
without changing branches. This helper does not use the official GUI at all: its headless uploader
uses the workspace's GodotSteam executable, so **no Steam branch switch is required**. The official
utility overwrites the title with the selected zip's filename; the helper deliberately preserves an
existing Workshop title instead.

Branch switching is deliberately not automated. It changes the Steam installation (often requiring
SteamCMD login and a game download) and can conflict with the running Steam client; do it once in the
Steam client UI if you want the official GUI utility. The helper does not switch the branch back and
forth.

## Per-mod bookkeeping: `.brotato-publish.json`

The file lives inside the mod and is excluded from release zips because `build_mod` skips every
`.brotato-*` file.

```json
{
  "workshop_id": "1234567890",
  "preview": "docs/mods/MyName-CoolThing/preview.png",
  "visibility": "private",
  "tags": ["Characters", "New Mechanics"],
  "last_published_version": "0.1.0",
  "last_published_at": "2026-12-15T16:00:00Z",
  "last_published_zip": "dist/MyName-CoolThing.zip"
}
```

| Field | Meaning |
|---|---|
| `workshop_id` | Steam Workshop published-file id. Empty until first upload/record. |
| `preview` | Optional preview image path (workspace-relative or absolute). |
| `visibility` | Optional `public`, `friends`, `private`, or `unlisted`. Omitted/empty means "leave unchanged"; a new item starts private on Steam. |
| `tags` | Optional array of Brotato Workshop tag names. Empty/omitted means "leave tags unchanged". |
| `last_published_version` | Manifest `version_number` from the last successful automated upload. |
| `last_published_at` | UTC timestamp of the last successful automated upload. |
| `last_published_zip` | The zip path value used for the last successful upload. |

The helper reads the file, applies command-line overrides, and writes the complete known schema.
The Python and PowerShell variants preserve unrelated keys; the Bash fallback rewrites only the
known schema (use the Python/PowerShell variant or edit the file by hand if you keep custom keys).
`--record ID` fills `workshop_id` without uploading; use it after an upload done through the
official GUI.

The helper uses the mod id as the Workshop title only when creating an item or when the existing
item's title is empty. Before updating an existing item it queries the item details; a non-empty
title (including one the author set on the Steam Workshop page) is retained and `setItemTitle` is
not called. If the title query fails, the helper skips the title write rather than risk overwriting
it. Descriptions, change notes, screenshots, and additional images remain managed on the Steam
Workshop page.

## Preview images

- `.png`, `.jpg`, or `.jpeg`.
- Must be non-empty and at most 1,000,000 bytes (Steam's limit; larger files can produce upload
  error 25).
- The helper checks this before launching Steam.
- Steam can cache an icon; the Wiki notes that an item icon/preview can only be changed with a new
  upload.

## Manual page copy: `WORKSHOP.md`

`publish_mod --workshop-page` (PowerShell `-WorkshopPage`/`-Page`, Bash `--workshop-page`/`--page`)
creates `docs/mods/<ModId>/WORKSHOP.md` from the manifest and current bookkeeping and exits. It never
overwrites an existing file. The file lists:

- helper-managed fields (Workshop item id, preview, visibility, tags, manifest version);
- manual page fields: title note, description, required/optional dependencies, change notes, and
  screenshots/additional images;
- the title-retention rule and an upload checklist.

It is a copy checklist, not an upload input: the helper never parses it, and the page description
and change notes remain manual Steam Workshop edits. The three helper variants generate equivalent
sections; the Bash variant uses the current metadata and manifest values it can read without a JSON
parser.

## Modes and examples

```bash
# prepare only: validates the zip, preview, metadata, and tooling
python scripts/publish_mod.py <mod-folder> --workspace <workspace> --preview docs/mods/<id>/preview.png

# first upload: creates a new item and records its id
python scripts/publish_mod.py <mod-folder> --new --upload --workspace <workspace>

# subsequent uploads use the recorded id
python scripts/publish_mod.py <mod-folder> --upload --workspace <workspace>

# record an id from a manual/official-GUI upload
python scripts/publish_mod.py <mod-folder> --record <workshop-id>

# scaffold the manual page-copy checklist (does not overwrite an existing file)
python scripts/publish_mod.py <mod-folder> --workshop-page
```

PowerShell uses the same options with `-Name` switches (`-Workspace`, `-Preview`, `-Upload`, `-New`,
`-Record`, `-Visibility`, `-Tags`, `-WorkshopId`, `-WorkshopPage`, `-Godot`, `-Timeout`); Bash uses
`--name` flags.

If metadata already has a `workshop_id`, `--new` is refused to avoid creating an accidental
duplicate; remove the id from the file first.

## What can go wrong

- **Steam not running / not logged in**: the uploader returns an error and the helper exits 1. Start
  Steam and retry.
- **Workshop legal agreement**: the result can set `needs_tos`; accept the agreement in the Steam
  client and rerun. On a first `--new`, the new item id may already have been recorded even when the
  following content update failed; retry with `--upload`.
- **Preview error 25 / LimitExceeded**: check the image is <=1 MB and one of the accepted formats.
- **Access denied / service read-only**: confirm the account owns the game and has no recent
  SteamGuard/password restriction.
- **A 2-step new upload failed after create**: the helper records the created id when the uploader
  reports it, so the next run can update it without creating another item.
- **Wrong item updated**: inspect `workshop_id` in the per-mod metadata before using `--workshop-id`
  or `--record`.
- **Custom title disappeared**: the official `GodotWorkshopUtility.exe` overwrites the title from the
  selected zip's filename. Use the helper (which preserves an existing title) or set the title again
  after an official-GUI re-upload.
- **`WORKSHOP.md` did not change**: the scaffold intentionally leaves an existing file alone; edit it
  manually or delete it and rerun `--workshop-page`.
- **No actual upload was tested by the skill suite in CI**: Steam credentials and a live Workshop
  item are required. Always use the prepare mode first and inspect the planned item.

## Sources checked

- <https://github.com/Blobfish-Games/godot-workshop-utility> — upstream source; GUI upload flow.
- <https://wiki.godotmodding.com/guides/modding/tools/workshop_uploader/> — Workshop uploader usage
  and Steam error codes; icon/preview and title overwrite notes.
- <https://wiki.godotmodding.com/guides/modding/distributing_mods/> — Steam distribution notes.
- <https://godotsteam.com/> — GodotSteam Workshop/UGC API documentation.
- The GodotSteam v3.28 headers (`createItem`, `startItemUpdate`, `submitItemUpdate`,
  `createQueryUGCDetailsRequest`, `getQueryUGCResult`, item callbacks, visibility enums) used to
  implement the headless uploader and existing-title preservation.
