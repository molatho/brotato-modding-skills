# ModOptions client

`dami-ModOptions` (or the `Oudstand-ModOptions` fork) provides the in-game settings tab. It is a pure dependency mod; your mod registers its options with it.

- Source repo: <https://github.com/BrotatoMods/Brotato-Mod-Options> (mod folder `dami-ModOptions`).
- Add it with `brotato-workspace` `deps add https://github.com/BrotatoMods/Brotato-Mod-Options`, and declare `dami-ModOptions` in your manifest (`dependencies`, or `optional_dependencies` if the mod works without the tab). Do not copy the dependency into your mod or zip.

## Registering options

The ModOptions node lives under the `ModLoader` node:

```
/root/ModLoader/dami-ModOptions/ModOptions      # or Oudstand-ModOptions
```

Adapted from Tinki-BigMapSolo2; the full equivalent is `references/examples/big_map/mod_main.gd` (clean consumer):

```gdscript
const MOD_ID = "Tinki-BigMapSolo2"

func _ready():
    call_deferred("_register_mod_options")

func _get_mod_options() -> Node:
    var root = get_tree().get_root()
    if not root: return null
    var mod_loader = root.get_node_or_null("ModLoader")
    if not mod_loader: return null
    var mod_options_mod = mod_loader.get_node_or_null("Oudstand-ModOptions")   # try both ids
    if not mod_options_mod: return null
    return mod_options_mod.get_node_or_null("ModOptions")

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
        ModLoaderLog.error("Failed to register options", "BigMapSolo2")
        return

    mod_options.register_mod_options(MOD_ID, {
        "tab_title": "Big Map Solo 2",
        "options": [
            {"type": "toggle", "id": "locked_wide_camera", "label": "Locked Wide Camera", "default": true},
            {"type": "slider", "id": "zoom_intensity", "label": "Wide View Zoom Level",
             "default": 1.0, "min": 0.0, "max": 1.0, "step": 0.05},
            {"type": "dropdown", "id": "toggle_hotkey", "label": "Quick Toggle Input",
             "default": "Mouse - Middle Click",
             "choices": ["None", "Mouse - Middle Click", "Keyboard - Z", "Keyboard - X"]}
        ],
        "info_text": "Customize your camera behavior."
    })
```

## Reading and writing

```gdscript
var value = mod_options.get_value(MOD_ID, "locked_wide_camera")
mod_options.set_value(MOD_ID, "locked_wide_camera", false)
mod_options.connect("config_changed", self, "_on_config_changed")
# signal handler
func _on_config_changed(mod_id: String, option_id: String, new_value) -> void:
    if mod_id != MOD_ID: return
    # apply new_value
```

## Traps (all observed in real mods)

- **Ordering.** Every mod's `_init()` runs before any mod's `_ready()`, and ModOptions' node tree may not exist yet. Register from `_ready()` with `call_deferred(...)` and a **timer-based retry loop**, not recursion.
- **`set_value()` does not refresh the injected widget.** BigMap works around it:

```gdscript
var checkbox = get_tree().get_root().find_node("LockedWideCameraButton", true, false)
if checkbox and checkbox is CheckButton:
    checkbox.set_block_signals(true)
    checkbox.pressed = !camera_mode
    checkbox.set_block_signals(false)
```

- **`enum_` prefix.** When routing through ModOptions' `ModsConfigInterface.on_setting_changed`, multi-choice settings get an `enum_` prefix; `ImprovedTooltips` compensates with `key = "enum_" + key`.
- **Dependency-id mismatch.** BigMap's manifest depends on `"Oudstand-ModOptions"` while the fixed mods folder is `dami-ModOptions`; look up both node names. Declare the id you actually target in your manifest.
- **Dependencies live on the workshop page / manifest**, not inside your zip.
- ModOptions is a *namespace* under `ModLoader`, not a root autoload; adding a tab entry is done by extending `res://ui/menus/ingame/pause_menu.gd` (see the UI skill).
