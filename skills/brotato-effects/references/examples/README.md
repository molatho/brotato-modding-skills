# Effect examples

Standalone, semantically equivalent reference files. They are not vanilla copies; they show the
same shape as the vanilla examples cited in `references/effect-model.md`.

| File | Modelled on | Purpose |
|---|---|---|
| `references/examples/custom_effect_example.gd` | `effects/items/gain_stat_for_every_stat_effect.gd` | custom `Effect` subclass: extra exports, `get_id()`, `apply`/`unapply`, `get_args`/`get_args_tool`, serialize hooks |
| `references/examples/custom_effect_example.tres` | an effect `.tres` for that subclass | shows how the `.tres` points at the custom script and carries its exports |

The vanilla effect scripts named in `references/effect-model.md`
(`burn_chance_effect.gd`, `class_bonus_effect.gd`, `convert_stat_effect.gd`,
`gain_stat_for_every_stat_effect.gd`, `projectile_effect.gd`,
`stat_gains_modification_effect.gd`, `stat_cap_effect.gd`, `swap_max_min_stat_effect.gd`,
`structure_effect.gd`, `turret_effect.gd`) are game files under `res://effects/`, available
after `brotato-mod-setup`. They are not bundled here.

The custom effect `.tres` points to a script under
`res://mods-unpacked/MyName-CoolThing/effects/` — adjust the path to your own mod folder.

`Effect` signatures used above (from the bundled game's `res://items/global/effect.gd`):
`apply(player_index: int)`, `unapply(player_index: int)`,
`get_args(player_index: int) -> Array`, `get_args_tool() -> Array`,
`serialize() -> Dictionary`, `deserialize_and_merge(serialized: Dictionary)`.
