---
name: brotato-ui-modding
description: Add or modify Brotato UI — inject nodes into vanilla menus, add tab buttons and pages to pause/title screens, restyle tooltips and labels, and build custom scenes under mods-unpacked. Use when the user wants a HUD widget, a new menu tab, a tooltip change, or a custom UI screen in Brotato.
---

# Brotato UI Modding

Add or change UI. UI node names and private members are the least stable API in the game: prefer the least invasive approach and verify in-game.

## When to use

- "Add a UI element" / "new tab" / "tooltip" / "HUD".
- The UI must appear in the pause menu or title screen.
- A vanilla label needs different text or formatting.

For a settings screen, prefer **ModOptions** (`dami-ModOptions`) — see `brotato-mod-settings`; it is the de-facto options UI, so avoid rebuilding settings tabs by hand. Use the custom-tab recipe below for non-settings pages or when a specific custom UI is required.

## Invasiveness ladder (prefer the top)

1. **Restyle/format an existing label** — extend its script and change text/format in place.
2. **Inject a node into a vanilla scene** — instantiate your `.tscn` and `add_child` it from an extension of the owning menu.
3. **Add a whole tab/page** — duplicate a vanilla tab button, append your page to `tab_container`, push paths into `buttons_tab` / `buttons_tab_np`.
4. **Replace a whole scene** — only via a script extension of its root script, or `save_scene()` on a mutated instance.

Ship your `.tscn` under `mods-unpacked/<id>/` and `load()` it with an absolute `res://mods-unpacked/<id>/...` path.

## Canonical recipe — add a tab to the pause menu

Adapted from dami-ModOptions (equivalent script at `references/examples/mod_options/extension_pause_menu.gd`):

```gdscript
extends "res://ui/menus/ingame/pause_menu.gd"

var option_tab = load("res://mods-unpacked/MyName-CoolThing/ui/my_tab.tscn")

func _ready():
    var button_container = _menu_options.get_node_or_null("Buttons/HBoxContainer2")
    var button_controller = _menu_options.get_node_or_null("Buttons")
    var last_button_index = button_container.get_child_count() - 2
    var last_button = button_container.get_child(last_button_index)
    var new_button = last_button.duplicate()
    new_button.name = "ButtonMyTab"
    button_container.add_child_below_node(last_button, new_button)
    new_button.connect("pressed", button_controller, "_change_tab", [last_button_index])
    new_button.text = "My Mod"
    button_controller.buttons_tab_np.push_back(new_button.get_path())
    button_controller.tab_container.add_child(option_tab.instance())
    button_controller.buttons_tab.push_back(new_button)
```

Key moves: reach into private refs (normal in mods), duplicate a vanilla button for styling, connect with Godot 3 form `connect("sig", target, "method", [args])`, append the page to `tab_container`, register the button in **both** `buttons_tab_np` (paths) and `buttons_tab` (nodes).

The title screen is `res://ui/menus/title_screen/title_screen.gd`; mirror the same pattern.

## Text and translations

- Descriptions are RichTextLabel strings; supported markup is `[color=#RRGGBB]`, `[img=20x20]res://…[/img]`, `\n`. No `[b]`/`[i]`.
- Stat icons: `[img=20x20]res://items/stats/max_hp.png[/img]`; scaled via `Utils.get_scaling_stat_text(stat_name)`.
- Colours: `Utils.POS_COLOR_STR`, `NEG_COLOR_STR`, `GRAY_COLOR_STR`, `GOLD_COLOR`, `SECONDARY_FONT_COLOR`; tier colours on `ItemService`.
- Add translations as CSV then register the generated `.translation` files via `ModLoaderMod.add_translation(...)`.

Details and the full colour/icon tables are in `references/text-and-bbcode.md`.

## Finding the right node

- Grep the recovered project's `res://ui/` for the `.tscn`/`.gd`.
- Remote scene tree in the editor is the fastest way to read exact node paths.
- Some UI scripts are only `.gdc` after recovery; check a `.gd` exists before writing an extension against it.

## Verification

- The node/tab appears in the running game and survives menu transitions.
- No `null` node access warnings in `godot.log`.
- Packaged test (zip + workshop folder) still shows the UI.

## Pitfalls

- `_menu_options` and node names change between game versions — pin `compatible_game_version` or use the `CrashReporter.VERSION` pattern.
- A missing node at `_ready()` should log a warning and fail gracefully, not crash the menu.
- Loading scenes with relative paths breaks once installed; use `res://mods-unpacked/<id>/...`.
- Controls created before the extension is installed keep the vanilla script — install in `_init()`.

## References

- `references/examples/README.md` — runnable reference scripts for tooltip restyling and pause/title tab injection.
- `references/ui-injection.md` — injection ladder, full pause-menu recipe, scene helpers, version sensitivity.
- `references/text-and-bbcode.md` — markup support, colours, stat icons, placeholders, translation workflow.
