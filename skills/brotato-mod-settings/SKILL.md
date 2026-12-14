---
name: brotato-mod-settings
description: Add configuration and settings to a Brotato mod — config_schema defaults and validation, the ModLoaderConfig API, user config files under %APPDATA%/Brotato/configs, and ModOptions tab registration with the correct _ready/retry lifecycle. Use when the user wants mod options, a settings tab, persisted config, or to read/write a mod's config at runtime.
---

# Brotato Mod Settings

Give a mod persisted settings, optionally with an in-game tab. Two mechanisms exist; many mods use both.

**Recommended when settings are player-facing:** use **ModOptions** for the in-game settings UI and a `config_schema` for persisted defaults. ModOptions is the de-facto options menu; prefer it over building a custom settings screen. `config_schema` alone is right when the mod has no player-facing options (hidden config), or when the user explicitly wants zero dependencies — do not add ModOptions just for a config the player never sees.

## When to use

- "Add options to my mod" / "a settings menu" / "remember a toggle".
- The mod must read or write persisted config.
- A ModOptions tab does not appear or does not update.

## Choose the mechanism

| Need | Mechanism |
|---|---|
| players can change options in-game (recommended for any player-facing setting) | **B.** ModOptions registration (depends on `dami-ModOptions` / `Oudstand-ModOptions`) + **A.** for storage |
| persisted, validated defaults; no UI, or you deliberately provide your own UI | **A.** `config_schema` + `ModLoaderConfig` (zero dependency) |
| only a hidden config for the author | **A** alone |

## A. `config_schema` + `ModLoaderConfig`

Declare a JSON Schema in the manifest:

```json
"config_schema": {
  "title": "Cool Thing",
  "type": "object",
  "properties": {
    "SHARE_COMMON_BOX": { "type": "boolean", "title": "Share common loot boxes", "default": true },
    "MODE": { "type": "string", "enum": ["A", "B"], "default": "A" }
  }
}
```

The loader generates `user://configs/<mod_id>/default.json` (= `%APPDATA%\Brotato\configs\<mod_id>\default.json`) from the defaults, validates it, and regenerates it when the schema hash changes.

Read at runtime:

```gdscript
var cfg: ModConfig = ModLoaderConfig.get_current_config("MyName-CoolThing")
var share: bool = cfg.data["SHARE_COMMON_BOX"]
```

Write from code:

```gdscript
cfg.data["MODE"] = "B"
ModLoaderConfig.update_config(cfg)     # validates + saves; name "default" cannot be updated
```

There is **no built-in settings UI** — users edit JSON, or ModOptions renders it. That is why ModOptions is the standard choice for player-facing settings.

## B. ModOptions tab

Get it as a dependency rather than re-implementing a settings UI:

- Mod id **`dami-ModOptions`**; source repo <https://github.com/BrotatoMods/Brotato-Mod-Options> (mod folder `dami-ModOptions`).
- Fetch with the `brotato-workspace` skill's `deps add https://github.com/BrotatoMods/Brotato-Mod-Options` (clones to `.deps/` and links it into `mods-unpacked/`; never vendor it), and declare `dami-ModOptions` in your `manifest.json` `dependencies`. Use `optional_dependencies` only if your mod still works when the tab cannot be shown.
- Check its `compatible_game_version` in the dependency's manifest before adopting it.

The ModOptions node is `/root/ModLoader/dami-ModOptions/ModOptions` (or `Oudstand-ModOptions` for the fork). Register from `_ready()` with `call_deferred` and a timer-based retry — ModOptions may not exist yet when other mods initialise:

```gdscript
func _ready():
    call_deferred("_register_mod_options")

func _get_mod_options() -> Node:
    var mod_loader = get_tree().get_root().get_node_or_null("ModLoader")
    if not mod_loader: return null
    for id in ["dami-ModOptions", "Oudstand-ModOptions"]:
        var mod = mod_loader.get_node_or_null(id)
        if mod:
            var mo = mod.get_node_or_null("ModOptions")
            if mo: return mo
    return null

func _register_mod_options() -> void:
    var mod_options = null
    var tries := 0
    while tries < 5:
        mod_options = _get_mod_options()
        if mod_options: break
        tries += 1
        if tries < 5:
            yield (get_tree().create_timer(0.2), "timeout")
    if not mod_options:
        ModLoaderLog.error("Failed to register options", MOD_ID)
        return
    mod_options.register_mod_options(MOD_ID, {
        "tab_title": "Cool Thing",
        "options": [
            {"type": "toggle", "id": "enabled", "label": "Enabled", "default": true},
            {"type": "slider", "id": "amount", "label": "Amount", "default": 1.0, "min": 0.0, "max": 1.0, "step": 0.05},
            {"type": "dropdown", "id": "mode", "label": "Mode", "default": "A", "choices": ["A", "B"]}
        ],
        "info_text": "Shown under the tab."
    })
```

Read/write: `mod_options.get_value(MOD_ID, "id")`, `mod_options.set_value(MOD_ID, "id", v)`, and connect to its `config_changed(mod_id, option_id, new_value)` signal.

## Verification

- `%APPDATA%\Brotato\configs\<mod_id>\default.json` exists with your defaults.
- The tab appears in pause and title screens.
- Changing a value takes effect (re-read or handle `config_changed`).

## Pitfalls

- Registering options in `_init()` before ModOptions exists → no tab, no visible error.
- `set_value()` does not refresh the injected widget — re-set the control with signals blocked.
- ModOptions prefixes multi-choice settings with `enum_` when routed through `ModsConfigInterface.on_setting_changed`.
- `enable_mods`/workshop: the ModOptions mod must be subscribed for its node to exist.
- Schema change regenerates `default.json`, discarding user edits to it.

## References

- `references/examples/README.md` — reference scripts for a ModOptions client and the per-mod JSON IO approach.
- `references/config-api.md` — `config_schema`, file locations, `ModLoaderConfig` API, `ModConfig` fields.
- `references/modoptions-client.md` — full registration example, `config_changed`, and all four known traps.
