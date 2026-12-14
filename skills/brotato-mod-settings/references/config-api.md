# Config API (`config_schema` + `ModLoaderConfig`)

Zero-dependency settings. The Mod Loader persists, validates, and versions a JSON file for you; it provides **no UI** (see `references/modoptions-client.md` for that).

## Declare a schema

Under `extra.godot.config_schema` in `manifest.json`:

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
      "compatible_game_version": ["1.2.0.6"],
      "config_schema": {
        "title": "Cool Thing",
        "type": "object",
        "properties": {
          "SHARE_COMMON_BOX": { "type": "boolean", "title": "Share common loot boxes", "default": true },
          "MAX_COUNT": { "type": "integer", "default": 3 },
          "MODE": { "type": "string", "enum": ["A", "B"], "default": "A" }
        }
      }
    }
  }
}
```

Property keywords seen in practice: `type` (`boolean`, `string`, `number`, `integer`, `object`), `title`, `description`, `default`, `enum`, nested `properties`.

## What the loader does with it

From `mod_manifest.gd::load_mod_config_defaults()`:

1. Generates `default.json` from every property's `default`, under `user://configs/<mod_id>/`.
2. Regenerates it when the schema's MD5 changes (cache in `mod_loader_cache.json`).
3. Validates user configs against the schema with the bundled `JSON_Schema_Validator`.
4. Failure logs `FATAL … The default config values for <namespace>-<name> are invalid. Configs will not be loaded.`

Paths at runtime:

```
%APPDATA%\Brotato\configs\<namespace>-<name>\default.json
%APPDATA%\Brotato\configs\<namespace>-<name>\<other-config-name>.json
```

## Reading values at runtime

```gdscript
var config: ModConfig = ModLoaderConfig.get_current_config("MyName-CoolThing")
var share_common: bool = config.data["SHARE_COMMON_BOX"]
```

Configs are loaded by the loader before mod `_init()` for mods that declare a `config_schema`; if your config is missing, the loader could not produce it.

## `ModLoaderConfig` — `res://addons/mod_loader/api/config.gd` (static)

| Method | Notes |
|---|---|
| `get_config(mod_id, config_name) -> ModConfig` | by name |
| `get_default_config(mod_id) -> ModConfig` | name is `"default"`; cannot be modified |
| `get_current_config(mod_id) -> ModConfig` | the profile's selected config |
| `get_current_config_name(mod_id) -> String` | |
| `get_config_schema(mod_id) -> Dictionary` | |
| `get_schema_for_prop(config, "a.b") -> Dictionary` | dotted traversal |
| `get_configs(mod_id) -> Dictionary` | |
| `create_config(mod_id, name, data) -> ModConfig` | |
| `update_config(config) -> ModConfig` | validates + saves; rejects `"default"` |
| `delete_config(config) -> bool` | |
| `set_current_config(config) -> void` | |

`ModConfig` carries `.data` (Dictionary), `.schema`, `.save_path`, `.is_valid`, `.validate()`, `.save_to_file()`, `.remove_file()`.

## Editing configs from code

```gdscript
var cfg := ModLoaderConfig.get_current_config(MOD_ID)
cfg.data["MODE"] = "B"
ModLoaderConfig.update_config(cfg)       # validates + saves; does not accept name "default"
```

## Notes and traps

- There is **no built-in settings UI**: users edit JSON or use a mod like ModOptions to render it. Many mods expose both.
- Changing the schema (even a description) changes its MD5 and `default.json` is regenerated — user edits to the default file are lost; custom named configs are unaffected.
- `ModLoaderLog` lines go to `%APPDATA%\Brotato\logs\modloader.log`.
- `ImprovedTooltips` also reads/writes its own per-mod JSON directly via `_ModLoaderFile.get_json_as_dict` and `ModConfig.new(...)`; that works but is internal API — prefer `ModLoaderConfig`. Local equivalent: `references/examples/improved_tooltips/config_io.gd`.
