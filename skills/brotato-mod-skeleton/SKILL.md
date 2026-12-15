---
name: brotato-mod-skeleton
description: Create, scaffold, or validate a new Brotato mod project — manifest.json fields and strict validation rules, the mod_main.gd entry point, dependencies, extensions folder, and the publishable zip layout. Use when starting a new Brotato mod, writing or fixing manifest.json, declaring dependencies/incompatibilities, or packaging a mod skeleton.
---

# Brotato Mod Skeleton

Create a mod that the loader accepts. Most "mod doesn't load" problems are wrong here, not in the code.

**Workspace:** if `.brotato.json` exists at the workspace root (see the `brotato-workspace` skill), create the mod under `<workspace>/<paths.mods>` — standard: `mods-unpacked/`. Without a marker, use the path the user gives or the project's `mods-unpacked/`. In an existing workspace, `brotato-workspace`'s `mods new <Namespace> <Name>` creates the minimal shell (manifest, `mod_main.gd`, `.brotato-playtest.json`, per-mod changelog) so you do not copy files by hand; use this skill for the full layout, manifest rules, and details.

**No-trust fallback:** if the user or environment won't run scripts from this repository, perform
the manifest checks manually using `scripts/README.md` instead of the validator scripts.

## When to use

- "Create a new Brotato mod" / "start a mod".
- Writing or repairing `manifest.json`.
- A mod is not loading and you suspect the manifest or folder name.
- Adding dependencies, incompatibilities, or packaging a zip.

## Hard rules (the loader rejects violations)

- Folder name **must equal** `<namespace>-<name>`. Both halves match `^[a-zA-Z0-9_]{3,}$`.
- `version_number` is strict semver `x.y.z`, ≤16 chars.
- Required root keys: `name, namespace, version_number, description, website_url, dependencies, extra`.
- Required `extra.godot`: `authors, compatible_mod_loader_version, compatible_game_version`.
- Required files: `manifest.json` and `mod_main.gd` (`extends Node`). Optional: `overwrites.gd`.
- Any id referenced in `dependencies` / `optional_dependencies` / `incompatibilities` / `load_before`: exactly one hyphen, ≥7 chars, valid namespace and name.
- No self-reference, and no id in two relationship arrays.
- Vanilla files cannot be overwritten (packs mount with `replace_files=false`).

## Workflow

### 1. Pick the id and create the folder

Choose `namespace` (you) and `name` (the mod); the folder is `<mods>/<namespace>-<name>/` (standard: `mods-unpacked/` at the workspace root).

**Check the id before asking the user.** Each half must match `^[A-Za-z0-9_]{3,}$` (letters, digits, underscore; at least 3 characters; no spaces or hyphens inside a half). The combined `namespace-name` has exactly one hyphen and must equal the folder name. If a proposed id fails, correct it and present the corrected one — do not ask the user to confirm an invalid id.

```
mods-unpacked/MyName-CoolThing/
├── manifest.json
├── mod_main.gd
├── .brotato-playtest.json # optional per-mod playtest recipe (excluded from zips)
├── .brotato-publish.json  # optional per-mod Workshop bookkeeping (excluded from zips)
├── extensions/            # only if you patch vanilla scripts
├── translations/          # only if you add text
└── content/               # .tres payload if you add content
```

### 2. Write `manifest.json`

```json
{
  "name": "CoolThing",
  "namespace": "MyName",
  "version_number": "1.0.0",
  "description": "One sentence.",
  "website_url": "",
  "dependencies": [],
  "extra": {
    "godot": {
      "authors": ["MyName"],
      "compatible_mod_loader_version": ["6.3.0"],
      "compatible_game_version": ["1.2.0.6"]
    }
  }
}
```

Optional fields: `optional_dependencies`, `incompatibilities`, `load_before`, `tags`, `config_schema`, `description_rich`, `image`. A mod must not reference itself and must not put the same id in two arrays.

### 3. Write `mod_main.gd`

```gdscript
extends Node

const MOD_ID := "MyName-CoolThing"
const LOG_NAME := "CoolThing:Main"

func _init() -> void:
    # Install script extensions here only. Content registration belongs after
    # the autoloads exist (see brotato-content-authoring's deferred recipe).
    var dir := ModLoaderMod.get_unpacked_dir().plus_file(MOD_ID)
    ModLoaderMod.install_script_extension(dir.plus_file("extensions/main.gd"))
    ModLoaderLog.info("Installed main.gd extension", LOG_NAME)
```

- `_init()` runs during loader initialisation and **before** `ItemService`/`ProgressData` exist. **Install script extensions here only.**
- `_ready()` is for later work: ModOptions registration (with retry) and content registration. For content, call `call_deferred("_register_content")` from `_ready()`, then follow `brotato-content-authoring`'s set-based recipe; do not register content in `_init()`.
- Never `yield` inside `_init()`.

### Dependencies worth adding (encouraged when they fit)

Prefer an established dependency over re-implementing its job:

| If the mod… | Add (manifest id) | Source repo |
|---|---|---|
| lets players change settings | **`dami-ModOptions`** | <https://github.com/BrotatoMods/Brotato-Mod-Options> |
| adds more than one trivial item/weapon/character | **ContentLoader** — `Darkly77-ContentLoader` (+ `Darkly77-Brotils`), or **NewContentLoader** — `Yoko-NewContentLoader` | <https://github.com/BrotatoMods/Brotato-ContentLoader>, <https://github.com/BrotatoMods/Brotato-Brotils>, <https://github.com/CYoJkoY/Yoko-NewContentLoader> |

- Declare them in `manifest.json` `dependencies` (or `optional_dependencies` only if the mod still works when they are absent).
- Fetch them with the `brotato-workspace` skill's `deps add <git-url>`; they are git-cloned into `.deps/` and linked into `mods-unpacked/`, never vendored into your mod.
- Check each dependency's `compatible_game_version` before adopting it.
- Where it does not fit (no player-facing settings, or one tiny content resource), a dependency is unnecessary — don't add one for its own sake.

### 4. Add what the mod needs

- Behaviour change → `brotato-script-extension` skill (`extensions/`).
- Items / weapons / characters → `brotato-content-authoring` skill.
- Effects → `brotato-effects` skill.
- Settings → `brotato-mod-settings` skill.
- UI → `brotato-ui-modding` skill.

### 5. Validate

Run the first validator available in your environment — all three implement the same rules and return 0 (valid) / 1 (errors):

```bash
# Python 3
python scripts/validate_manifest.py <mod-folder>

# Windows PowerShell (built-in) or PowerShell 7
powershell -ExecutionPolicy Bypass -File scripts/validate_manifest.ps1 <mod-folder>
pwsh -File scripts/validate_manifest.ps1 <mod-folder>

# Bash (POSIX tools only; uses python/node/jq only if present for JSON syntax)
bash scripts/validate_manifest.sh <mod-folder>
```

Do not assume Python exists; pick what the environment has.

This validator covers the manifest and required files only. The `brotato-test-and-publish` skill adds `validate_mod` (res:// references, extension targets, asset/CSV `.import` sidecars, import cache) and `build_mod` (zip construction + layout verification).

### 6. Build the zip

Zip root mirrors the project: `.import/` (your own assets only) plus `mods-unpacked/<namespace>-<name>/…`. Exclude dependency mods and vanilla files. With the workspace layout, build into `dist/` and take `.import/` from the workspace's `.import/` staging (run `stage-imports` in the `brotato-workspace` skill first). Then test in the packaged loop (see `brotato-test-and-publish`).

## Manifest rules in brief

| Mistake | Effect |
|---|---|
| folder name ≠ `namespace-name` | mod rejected |
| `version_number` like `1.0` or `v1.0.0` | `Invalid semantic version` |
| namespace/name with space or <3 chars | `Invalid name or namespace` |
| missing `website_url` or `description` key | rejected |
| same id in `dependencies` and `incompatibilities` | rejected |
| `compatible_mod_loader_version` missing or not an array of semver | rejected/warned |

## Verification

- Validator exits 0.
- `modloader.log` shows `Initializing -> <id>` after launch.
- Mod menu shows the mod (when you test in the Steam UI).

## References

- `references/manifest.md` — full field schema, all validation rules, loader error messages.
- `references/zip-layout.md` — publishable layout, `.import` rules, testing locations.
- `scripts/validate_manifest.py` / `.ps1` / `.sh` — the validator set.
