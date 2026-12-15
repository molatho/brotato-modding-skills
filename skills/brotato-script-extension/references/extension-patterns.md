# Script extension patterns

## Mechanism (read this before writing one)

There is **no `add_hook` / `install_script_hooks` / hook chain** in the bundled ModLoader 6.3.0. Script extensions are the only code-patching mechanism.

An extension is a `.gd` whose first line declares the vanilla script it replaces:

```gdscript
extends "res://<exact vanilla path>"
```

On install (`internal/script_extension.gd:94-131`):

```gdscript
var child_script := load(extension_path)
child_script.reload()
var parent_script := child_script.get_base_script()
ModLoaderStore.saved_scripts[parent_script.resource_path].append(child_script)
child_script.take_over_path(parent_script.resource_path)
```

`take_over_path` makes every existing and future instance of the vanilla script use your subclass. Calling the original uses Godot 3 super syntax: **`.method_name(args)`**, not `super.method_name()`. Notification callbacks are different: `_ready` already reaches the base script, so an extension's `_ready()` must not call `._ready()` (that runs the base setup twice; vanilla `player.gd` asserts in `init_effect_behaviors`).

Install it from `mod_main.gd::_init()`:

```gdscript
func _init() -> void:
    var dir := ModLoaderMod.get_unpacked_dir().plus_file("MyName-CoolThing")
    ModLoaderMod.install_script_extension(dir.plus_file("extensions/main.gd"))
```

Extension install happens **after all mods' `_init()`**, so registering late (in `_ready()` or from gameplay) risks instances that were created with the vanilla script. Install in `_init()`.

Ordering: extensions are sorted by inheritance chain, then by mod load order (`InheritanceSorting`), so stacked extensions from several mods compose predictably.

Mirror the vanilla path under `extensions/` (e.g. `extensions/singletons/item_service.gd`). The loader does not require it, but it keeps multi-version trees readable.

## Pattern 1 — guard → delegate → extend (safest rework)

Adapted from Coop-SharedLootBoxes; the full standalone equivalent is
`references/examples/coop_shared_loot_boxes/extension_main.gd`:

```gdscript
extends "res://main.gd"

func on_consumable_picked_up(consumable: Node, player_index: int) -> void:
    if consumable.already_picked_up:
        .on_consumable_picked_up(consumable, player_index)
        return

    var player_count: int = RunData.get_player_count()
    var sizes_before := []
    for i in player_count:
        sizes_before.push_back(_consumables_to_process[i].size())

    .on_consumable_picked_up(consumable, player_index)

    if player_count < 2 or not _shared_loot_should_share(consumable_data):
        return
    # … add the sharing behaviour
```

Snapshot private state, run vanilla, then add the delta. Private members (`_consumables_to_process`) are fair game but version-sensitive.

## Pattern 2 — pre/post wrap

Adapted from Yoko-NewContentLoader; equivalent: `references/examples/new_content_loader/extension_item_service.gd`:

```gdscript
extends "res://singletons/item_service.gd"

func get_stat(stat_hash: int) -> StatData:
    var stat: StatData = .get_stat(stat_hash)
    if stat != null:
        return stat
    for content in ProgressData.ncl_get_registered_contents():
        for content_stat in content.stats:
            if content_stat.stat_hash == stat_hash:
                return content_stat
    return null
```

Defer to vanilla when it produces a result, extend when it returns null / empty.

## Pattern 3 — conditional branch on a config flag

Adapted from Tinki-BigMapSolo2; equivalent: `references/examples/big_map/extension_my_camera.gd`:

```gdscript
func _adjust_zoom(alive_targets: Array, delta: float) -> void:
    if not camera_mode and not RunData.is_coop_run:
        var zoom_val = 1.0 + (zoom_intensity * (_max_zoom - 1.0))
        zoom = Vector2(zoom_val, zoom_val)
        return
    ._adjust_zoom(alive_targets, delta)
```

Keep the vanilla path intact behind the flag so disabling your feature restores vanilla exactly.

## Pattern 4 — inject into a vanilla UI tree

Adapted from dami-ModOptions; equivalent: `references/examples/mod_options/extension_pause_menu.gd`:

```gdscript
extends "res://ui/menus/ingame/pause_menu.gd"

var option_tab = load("res://mods-unpacked/dami-ModOptions/mod_options_tab/mod_options_tab.tscn")

func _ready():
    var button_container = _menu_options.get_node_or_null("Buttons/HBoxContainer2")
    var button_controller = _menu_options.get_node_or_null("Buttons")
    var last_button_index = button_container.get_child_count() - 2
    var last_button = button_container.get_child(last_button_index)
    var mod_options_button = last_button.duplicate()
    mod_options_button.name = "ButtonModOptions"
    button_container.add_child_below_node(last_button, mod_options_button)
    mod_options_button.connect("pressed", button_controller, "_change_tab", [last_button_index])
    mod_options_button.text = "Mods"
    mod_options_button.icon = preload("res://mods-unpacked/dami-ModOptions/assets/mods_icon.png")
    button_controller.buttons_tab_np.push_back(mod_options_button.get_path())
    button_controller.tab_container.add_child(option_tab.instance())
    button_controller.buttons_tab.push_back(mod_options_button)
```

See the `brotato-ui-modding` skill for the full injection ladder.

## Findings to keep in mind

- The extension is the vanilla script as far as the engine is concerned; every instance, everywhere, is affected.
- A parse error in the extension shows in `godot.log`, and the game may keep running with the vanilla script.
- A missing `extends "res://…"` target logs an error and the extension never applies.
- Do not ship a file at the vanilla `res://` path expecting it to override — mods mount with `replace_files=false`.
- Watch for Godot 4 syntax creep in examples copied from the internet; the `brotato-mod-setup` skill has a Godot 3 vs 4 syntax reference.
