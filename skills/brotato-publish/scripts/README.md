# Manual fallback — publishing

`publish_mod.py`, `publish_mod.ps1`, and `publish_mod.sh` are conveniences. They validate a built
zip, drive a headless GodotSteam uploader, and maintain `.brotato-publish.json`. If you or the user
will not execute code from this repository, use this manual path instead. It covers every helper
mode: prepare, first upload, update, workshop-page scaffold, and record an id after an upload done
elsewhere.

The official `GodotWorkshopUtility.exe` is a GUI application; its `--help` output only describes
Godot engine flags, not an upload CLI. Use the GUI or a SteamCMD/Steamworks flow of your choice, then
bookkeeping by hand.

## 1. Check the build and preview

1. Confirm the zip exists and is non-empty. It must be a zip built by `build_mod` (or equivalently a
   zip with the root `mods-unpacked/<namespace>-<name>/manifest.json` and `mod_main.gd`).
2. Confirm the zip does not contain dependency mods and does not contain `.brotato-*` files
   (especially `.brotato-playtest.json` / `.brotato-publish.json`).
3. If you have a preview image, check:
   - extension `.png`, `.jpg`, or `.jpeg`;
   - non-empty and at most 1,000,000 bytes;
   - the path is accessible from the machine running the uploader.
4. Confirm Steam is running and logged in to an account that can publish Workshop content for
   Brotato.

## 2. Edit the bookkeeping file

File: `<mod-folder>/.brotato-publish.json`

Create or edit it by hand:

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

- `workshop_id` is the numeric Steam Workshop published-file id. Leave empty for a new item.
- `preview` is optional; omit or use `""` for none.
- `visibility` is optional: `public`, `friends`, `private`, or `unlisted`. Omit or use `""` to leave
  the current visibility unchanged. New items default to private on Steam.
- `tags` is optional; use names from the game's `steam_data.json` `tags` list. Leave `[]` to avoid
  changing tags.
- `last_published_version` / `last_published_at` / `last_published_zip` are bookkeeping; set them
  after a successful upload if you want the same records the helper writes.
- Keep `preview` workspace-relative or absolute. The helper sets the title to the mod id only for a
  new item or an empty existing title; if you set a title on the Workshop page, later helper updates
  retain it. The official GUI utility instead sets the title from the selected zip's filename; set
  the title after an official-GUI upload or use the helper if retaining it matters.
- Descriptions, change notes, and extra images are managed on the Steam page. The helper does not
  upload them. See the manual page-copy section below.
- This file is inside the mod folder but excluded from release zips because it starts with
  `.brotato-`.

## Manual page copy (WORKSHOP.md)

The helper can scaffold `docs/mods/<ModId>/WORKSHOP.md` (without executing the helper, create the
file by hand). It is a copy/checklist, not an upload input. Include:

- helper-managed values: Workshop item id, preview path, visibility, tags, manifest version;
- manual page fields: title note, description, required and optional dependencies, change notes,
  screenshots/additional images;
- the title-retention rule and an upload checklist.

The helper never overwrites an existing `WORKSHOP.md` and never parses it. When using the manual
upload path, copy the description/change notes/dependencies into the Steam page by hand.

## 3. Upload with the official GodotWorkshopUtility

1. The utility is shipped through Brotato's `modding` Steam beta branch. If
   `GodotWorkshopUtility.exe` is missing, switch Brotato to `modding` in Steam
   (Properties → Betas → modding) once so Steam installs it. If the file is already present in the
   game folder beside `steam_data.json`, you can use it without switching branches.
2. Start the utility while Steam is running. It reads the game folder's `steam_data.json`; do not
   copy the executable elsewhere.
3. For a **first upload**, leave the Workshop ID field empty and select the built zip. Press Upload;
   Steam creates a new item and the utility prints the generated workshop id in its console. Copy
   that id.
4. For an **update**, enter the existing Workshop id and select the zip. Press Upload.
5. Select the preview image and any of the tags shown from `steam_data.json` if you want to change
   them. Accept the Steam Workshop legal agreement if prompted.
6. After upload, edit the title/description/images, dependencies, and visibility on the Steam
   Workshop page. The official utility derives the title from the zip filename and overwrites it on
   its next upload; set a custom title after the official upload (or use the helper, which retains an
   existing title). Dependencies are not copied into the zip and must be declared/subscribed on
   Steam.
7. Put the resulting id into `workshop_id` in the metadata file. For bookkeeping you can also set
   `preview`, `visibility`, `tags`, `last_published_version`, `last_published_at` (UTC,
   `YYYY-MM-DDTHH:MM:SSZ`), and `last_published_zip`. Commit the metadata file; it is not shipped.
8. If you switched Brotato to the `modding` branch only to obtain the utility, you may switch back
   to your normal branch after uploading. This does not affect the metadata or the uploaded item.

## 4. Prepare/update behavior that the helper would have checked

Without executing the helper, reproduce its checks manually:

- folder name equals manifest `namespace-name`;
- built zip exists, is non-empty, and ends in `.zip`;
- preview path exists and meets the format/size limits above;
- `visibility` is empty or one of the four valid values;
- `workshop_id` is empty or a positive numeric id;
- for a first upload there is no existing `workshop_id`; for an update there is one (or you are
  intentionally using `--workshop-id` in the helper);
- metadata JSON is valid and no other top-level keys were accidentally removed.

The helper's `--upload` result records a new id even when the content update fails after item
creation, so keep the newly printed id if Steam reports an error during the first upload's second
step. Retry the update with that id instead of creating another item.

## Why the helper uses a headless uploader

The official utility is GUI-only. The helper runs a small GodotSteam project using the same
Workshop API calls and does not require the `modding` branch. The branch switch is only relevant for
obtaining/running the official GUI utility. See `references/workshop-publishing.md` for the
implementation notes and sources.
