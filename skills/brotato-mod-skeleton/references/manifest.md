# `manifest.json` — schema and validation rules

Source of truth: `res://addons/mod_loader/resources/mod_manifest.gd` and `mod_data.gd` (ModLoader 6.3.0). The loader validates with FATAL log lines; a rejected manifest means the mod never loads.

## Minimal working manifest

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

## Required keys

### Root (`REQUIRED_MANIFEST_KEYS_ROOT`)

| Key | Type | Rule |
|---|---|---|
| `name` | string | `^[a-zA-Z0-9_]{3,}$` — letters, digits, underscore only; ≥ 3 chars; no spaces/unicode |
| `namespace` | string | same regex. Together they form the mod id `<namespace>-<name>` |
| `version_number` | string | strict semver `x.y.z`; no `v` prefix, no leading zeros, no pre-release suffix; ≤ 16 chars |
| `website_url` | string | key must exist; may be `""` |
| `description` | string | key must exist |
| `dependencies` | array of mod ids | key must exist (may be `[]`) |
| `extra` | object | must contain `godot` |

### `extra.godot` (`REQUIRED_MANIFEST_KEYS_EXTRA`)

| Key | Type | Rule |
|---|---|---|
| `authors` | array of strings | — |
| `compatible_mod_loader_version` | array of semver strings | each must match `x.y.z` |
| `compatible_game_version` | array of strings | informational; not semver-validated, not a hard gate |

### Optional `extra.godot` keys

| Key | Type | Meaning |
|---|---|---|
| `optional_dependencies` | array of mod ids | loaded first if present |
| `incompatibilities` | array of mod ids | should not be loaded together |
| `load_before` | array of mod ids | order-only; **not** a dependency |
| `tags` | array of strings | e.g. `["Weapons", "GUI"]` |
| `config_schema` | object (JSON Schema) | generates `user://configs/<mod_id>/default.json` |
| `description_rich` | string | — |
| `image` | asset | — |

## Validation rules (all enforced by the loader)

1. **Mod id** = `namespace + "-" + name`. Any id referenced in `dependencies` / `optional_dependencies` / `incompatibilities` / `load_before` must contain **exactly one hyphen** and be **at least 7 characters**; its two halves must each match `^[a-zA-Z0-9_]{3,}$`.
2. **Directory name** must equal the mod id exactly. `mods-unpacked/MyName-CoolThing/` with manifest id `MyName-CoolThing`. Mismatch ⇒ `FATAL … Mod directory name "…" does not match the data in manifest.json. Expected "namespace-name"`.
3. **No self-reference** in any of the four relationship arrays.
4. **No id in two relationship arrays** — pairwise checks: `dependencies` vs `incompatibilities`; `optional_dependencies` vs `dependencies`; `optional_dependencies` vs `incompatibilities`; `load_before` vs each of the other three.
5. `load_before` is not a dependency: listing the same mod in both `dependencies` and `load_before` is rejected.
6. `compatible_mod_loader_version`: array form required since 6.x. A single string is deprecated and treated as `[value]`.

Rules 1–4 are fatal for the mod. `website_url`/`description` may be empty but the keys must exist.

## Files that must exist next to it

- `mod_main.gd` — required, `extends Node`
- `manifest.json` — required
- `overwrites.gd` — optional, plain script, instantiated at init (no Node)
- `extensions/`, `translations/`, `content/`, `assets/` — conventions, not required

## Validator

This skill ships the same validator in three languages. Run whichever works in your environment — all take the mod folder as the only argument and return 0 (valid) / 1 (errors) / 2 (usage/IO):

```bash
# Python 3
python scripts/validate_manifest.py <mod-folder>

# Windows PowerShell (built in) or PowerShell 7
powershell -ExecutionPolicy Bypass -File scripts/validate_manifest.ps1 <mod-folder>
pwsh -File scripts/validate_manifest.ps1 <mod-folder>

# Bash (bash + grep/sed/tr; uses python/node/jq only if present to check JSON syntax)
bash scripts/validate_manifest.sh <mod-folder>
```

It checks every rule above, the required files, and warns when `mod_main.gd` does not declare `extends Node`. All three were tested against the six reference mods (all pass with only empty-`website_url` warnings) and against a deliberately bad manifest (all fail with the same error count).

Note the loader logs errors under `ModLoader:ModManifest` / `ModLoader:ModData` in `%APPDATA%\Brotato\logs\modloader.log`.

## Common failures

| Manifest mistake | Loader message / effect |
|---|---|
| missing `website_url` | mod rejected at manifest creation |
| `"version_number": "1.0"` or `"v1.0.0"` | `Invalid semantic version` |
| `"namespace": "My Name"` | `Invalid name or namespace` |
| folder named `CoolThing` instead of `MyName-CoolThing` | `Mod directory name … does not match` |
| same id in `dependencies` and `incompatibilities` | `The mod -> … lists the same mod(s) … in … and …` |
| `compatible_mod_loader_version` missing | fatal, field required |
