# Script extension examples

Semantically equivalent, standalone reference scripts adapted from the six reference mods
used to research this suite. They are not the originals; they reproduce the same techniques
against the same vanilla scripts and are meant to be read and copied from.

| File | Adapted from | Technique |
|---|---|---|
| `references/examples/coop_shared_loot_boxes/extension_main.gd` | `Coop-SharedLootBoxes/extensions/main.gd` | guard → delegate → extend on `res://main.gd` |
| `references/examples/new_content_loader/extension_item_service.gd` | `Yoko-NewContentLoader/extensions/item_service.gd` | pre/post wrap on `res://singletons/item_service.gd` |
| `references/examples/big_map/extension_my_camera.gd` | `Tinki-BigMapSolo2/extensions/my_camera.gd` | conditional branch on a config flag |
| `references/examples/mod_options/extension_pause_menu.gd` | `dami-ModOptions/extensions/ui/menus/ingame/pause_menu.gd` | UI injection into a vanilla menu |
| `references/examples/improved_tooltips/mod_main.gd` | `_wl-ImprovedTooltips/mod_main.gd` | multi-version extension selection via `CrashReporter.VERSION` |

Each file starts with the vanilla `extends` target; the mod part is a normal `extensions/` file
installed from `mod_main.gd::_init()` with `ModLoaderMod.install_script_extension(...)`.

Related vanilla-side references used in the docs (not bundled; they live in the decompiled game
after `brotato-mod-setup`): `res://main.gd`, `res://singletons/item_service.gd`,
`res://global/my_camera.gd`, `res://ui/menus/ingame/pause_menu.gd`,
`res://ui/menus/title_screen/title_screen.gd`.
