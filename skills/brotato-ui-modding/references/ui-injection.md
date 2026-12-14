# UI injection recipes

UI changes are the least stable part of Brotato modding: node names and private members change between game versions. Prefer the least invasive option, and verify in-game after every change.

## Ladder (least → most invasive)

1. **Restyle/format an existing label** — extend its script and change text/format in place. Example: `references/examples/improved_tooltips/extension_item_description.gd` (adapted from ImprovedTooltips).
2. **Inject a node into a vanilla scene** — instantiate your `.tscn` and `add_child` it from an extension of the owning menu.
3. **Add a whole tab/page** — duplicate a vanilla tab button, append your page to `tab_container`, push paths into `buttons_tab` / `buttons_tab_np`.
4. **Replace a whole scene** — only via a script extension of its root script, or `save_scene()` on a mutated instance.

Ship your `.tscn` under `mods-unpacked/<id>/` and `load()` it with an absolute `res://mods-unpacked/<id>/...` path.

## Canonical example — add a tab to the pause menu

Adapted from dami-ModOptions; equivalent: `references/examples/mod_options/extension_pause_menu.gd` (this is how ModOptions exposes its settings tab):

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

Key moves:

- reach into private refs (`_menu_options`) from the vanilla script — normal practice;
- `duplicate()` a vanilla button to inherit its styling;
- connect with the Godot 3 form `connect("pressed", target, "method", [args])`;
- append the new page to `tab_container` and register the button in **both** `buttons_tab_np` (paths) and `buttons_tab` (nodes).

## Title screen

`ModOptions` extends `res://ui/menus/title_screen/title_screen.gd` for the title-screen entry point. Local equivalent: `references/examples/mod_options/extension_title_screen.gd`. Look for the corresponding `title_screen.gd` in the decompiled project to mirror the pattern.

## Mutating a packed scene instead

`ModLoaderMod` also exposes scene helpers:

| Method | Use |
|---|---|
| `append_node_in_scene(modified_scene, node_name, node_parent, instance_path, is_visible)` | add a node (optionally instantiated from `instance_path`) to a loaded scene |
| `save_scene(modified_scene, scene_path)` | pack the scene and `take_over_path(scene_path)` |

These are less common than script-extension `add_child`; prefer the ladder above.

## Finding the right node

- Grep the decompiled project's `ui/` tree for the relevant `.tscn`/`.gd`.
- Inspect the running game with the editor's remote scene tree (Game → Remote) — the fastest way to discover exact node paths.
- UI script files are among the most likely to be partially decompiled (`.gdc`); check the `.gd` exists before writing an extension against it.

## Version sensitivity

- Pin `compatible_game_version` and, if supporting several builds, use the `CrashReporter.VERSION` pattern (see the `brotato-script-extension` skill).
- A missing node at `_ready()` should log a warning and fail gracefully; do not crash the menu.
- Re-test after game updates: menus are the first thing to break.
