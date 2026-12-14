# UI modding examples

Standalone, semantically equivalent reference scripts adapted from the reference mods used to
research this suite. They are not the originals; they show the same techniques against the
same vanilla menu scripts.

| File | Adapted from | Technique |
|---|---|---|
| `references/examples/improved_tooltips/extension_item_description.gd` | `_wl-ImprovedTooltips/current/extensions/ui/menus/shop/item_description.gd` | restyle an existing tooltip/label by extending its script |
| `references/examples/mod_options/extension_pause_menu.gd` | `dami-ModOptions/extensions/ui/menus/ingame/pause_menu.gd` | add a tab to the pause menu |
| `references/examples/mod_options/extension_title_screen.gd` | `dami-ModOptions/extensions/ui/menus/title_screen/title_screen.gd` | add a tab to the title screen |

The tab scene path in the two ModOptions examples is a placeholder
(`res://mods-unpacked/MyName-CoolThing/ui/my_tab.tscn`) — point it at your own `.tscn`, which
should be a `Control` that fits a `TabContainer` page.

Vanilla targets (available after `brotato-mod-setup`; not bundled):
`res://ui/menus/shop/item_description.gd`, `res://ui/menus/ingame/pause_menu.gd`,
`res://ui/menus/title_screen/title_screen.gd`.
