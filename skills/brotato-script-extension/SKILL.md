---
name: brotato-script-extension
description: Patch or change Brotato's vanilla behaviour using script extensions — write the extends "res://..." child script, use take_over_path semantics, call the original with .method(), and stack extensions in load order. Use when changing a game mechanic, overriding or wrapping a vanilla method, modifying a singleton or UI script, or asking how to "hook" Brotato behaviour (there is no add_hook API; extensions are the only mechanism).
---

# Brotato Script Extensions

Change existing game behaviour. This is the dominant technique in Brotato modding and the only code-patching mechanism the bundled loader provides.

## When to use

- Any change to existing game behaviour: a singleton, a UI script, a weapon/enemy script.
- The user asks for a "hook", "patch", "override", or "modify vanilla".
- A mod must adapt to several game versions.

Do **not** reach for this when the request is pure data: an item/weapon/character definition or an existing effect key needs no code (see `brotato-effects` and `brotato-content-authoring`).

## Mechanism (do not deviate)

- There is **no `add_hook` / `install_script_hooks` / hook chain** in ModLoader 6.3.0.
- An extension starts with `extends "res://<exact vanilla path>"`.
- Install with `ModLoaderMod.install_script_extension(path)` in `mod_main.gd::_init()`.
- On install the loader calls `child_script.take_over_path(parent_script.resource_path)`; every existing and future instance of the vanilla script becomes your subclass.
- Call the original with `.method_name(args)` — Godot 3 super syntax, not `super.`.
- Notification callbacks such as `_ready` already reach the base script. Do **not** call `._ready()` from an extension's `_ready()`: it runs the base setup a second time (`player.gd` asserts in `init_effect_behaviors`).
- Install happens **after all mods' `_init()`**. Register in `_init()`, not `_ready()`.
- Multiple mods extending the same script stack by inheritance chain, then mod load order.
- Vanilla files cannot be overwritten; packs mount with `replace_files=false`.

## Workflow

1. **Locate the vanilla owner.** Grep the recovered project for a distinctive string (method name, message, node path). Most behaviour lives in `res://main.gd`, `res://singletons/*.gd`, and `res://ui/**/*.gd`.
2. **Create the extension** at `extensions/<mirrored vanilla path>.gd` with the exact `extends "res://…"` target.
3. **Override only what you need**, using one of the patterns below.
4. **Register it** from `_init()`.
5. **Test** and confirm the log line `Installing script extension: <vanilla> <- <your file>`.
6. **Check Godot 3 syntax** (no `@export`, no `await`, no typed arrays).

```gdscript
# mod_main.gd
func _init() -> void:
    var dir := ModLoaderMod.get_unpacked_dir().plus_file("MyName-CoolThing")
    ModLoaderMod.install_script_extension(dir.plus_file("extensions/ui/menus/shop/reroll_button.gd"))
```

## Patterns

**Guard → delegate → extend** (safest rework; adapted from Coop-SharedLootBoxes — full script at `references/examples/coop_shared_loot_boxes/extension_main.gd`):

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
    # … then add the sharing behaviour
```

**Pre/post wrap** (adapted from NewContentLoader — `references/examples/new_content_loader/extension_item_service.gd`): call `.get_stat(hash)`, return it if non-null, else fall back to mod content.

**Conditional branch on a config flag** (adapted from BigMapSolo2 — `references/examples/big_map/extension_my_camera.gd`): if the flag is on, set the value yourself and return; otherwise call `._adjust_zoom(...)` so vanilla behaviour is preserved exactly.

**UI injection** (adapted from ModOptions — `references/examples/mod_options/extension_pause_menu.gd`): reach into private refs, duplicate a vanilla button, add your tab, register it in `buttons_tab` / `buttons_tab_np` / `tab_container`. See `brotato-ui-modding`.

## Traps

- A parse error in the extension shows in `godot.log`; the game may keep running with the vanilla script — always grep the log for your file.
- A wrong `extends` path means the extension never applies.
- Installing late (`_ready()` or later) leaves already-created instances on the vanilla script.
- Private members (`_menu_options`, `_tiers_data`, `_consumables_to_process`) are version-sensitive; guard for `null` and pin `compatible_game_version`.
- Never ship a file at the vanilla `res://` path expecting override.
- `get_unpacked_dir()` already ends with `/`; join with `plus_file`.

## Version support

Use `CrashReporter.VERSION` to select an extension tree per game version (`legacy/`, `beta/`, `current/`), and list every tested version in `compatible_game_version`. Full recipe in `references/version-detection.md`.

## Verification

- `modloader.log` contains `Installing script extension: <vanilla path> <- <extension path>`.
- The behaviour changes in-game and vanilla paths still work when your flag is off.
- `godot.log` has no parse errors attributed to your scripts.
- For paths exercised only during a run, use `brotato-test-and-publish`'s `launch_test --playtest`; `--smoke` only checks content registration/unlock state.

## References

- `references/examples/README.md` — the local equivalents of the reference mods' example scripts.
- `references/extension-patterns.md` — the mechanism, four patterns with real mod citations, registration snippet.
- `references/version-detection.md` — `CrashReporter.VERSION` and multi-version extension trees.
