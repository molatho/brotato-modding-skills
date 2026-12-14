# Content-authoring examples

Standalone, semantically equivalent reference files adapted from the reference mods used to
research this suite (and from the vanilla resources it cites). They are not the originals;
they show the same shapes and registration steps.

| File | Adapted from | Purpose |
|---|---|---|
| `references/examples/more_ghost_expansion/NewContent.gd` | `Untargetable-MoreGhostExpansionPack/MGEPNewContent.gd` | one-line NewContent subclass for a content pack |
| `references/examples/more_ghost_expansion/NewContentData.tres` | `Untargetable-MoreGhostExpansionPack/NewContentData.tres` | minimal resource that points at the pack script |
| `references/examples/content_pack_registration.gd` | `Yoko-NewContentLoader/NewContent.gd` | simplified equivalent of `add_resources()` / `remove_resources()` |
| `references/examples/set_based_registration_mod_main.gd` | the set-based recipe in `references/registration.md` | primary no-framework registration for 1.2.0.6 |
| `references/examples/content_loader/content_loader_usage.gd` | the ContentLoader README usage example | calling `Darkly77-ContentLoader` from a mod (requires that dependency + `Darkly77-Brotils`) |
| `references/examples/character_visuals/player_extension.gd` | vanilla `entities/units/player/player.gd` | replacing the in-run character body and shadow for one character |
| `references/examples/character_visuals/character_panel_extension.gd` | vanilla `ui/menus/ingame/character_panel_ui.gd` | replacing the selection preview body/shadow and restoring the defaults |
| `references/examples/templates/item_data.tres` | `items/all/00_base_game/acid/acid_data.tres` | item resource template |
| `references/examples/templates/item_effect_stat.tres` | `items/all/00_base_game/acid/acid_effect_1.tres` | plain stat effect template |
| `references/examples/templates/weapon_data.tres` | `weapons/melee/awl/1/awl_data.tres` | weapon data template |
| `references/examples/templates/weapon_stats.tres` | `weapons/melee/awl/1/awl_stats.tres` | weapon stats template |
| `references/examples/templates/character_data.tres` | `items/characters/apprentice/apprentice_data.tres` | character data template |

**The `.tres` templates reference vanilla scripts via `res://items/...` and
`res://weapons/...` paths** (present in the decompiled project after `brotato-mod-setup`).
They are minimal: fill in `icon`, `scene`, `sets`, `item_appearances`, translation rows and
anything else the resource requires. The `my_id`/`weapon_id` values are placeholders — rename
them to your own ids.

Registration note: a `NewContent` subclass only declares content; it still needs to be
registered with the framework (see `references/registration.md` and `references/examples/content_pack_registration.gd`).
ContentLoader has its own guide in `references/content-loader.md`.
Vanilla files cited by the schema docs (`res://items/global/*.gd`, `res://weapons/...`,
`res://items/all/...`) live in the decompiled game and are not bundled in this skill.
