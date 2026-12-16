# Character schema

`CharacterData` extends `ItemParentData` (fields in `references/item-schema.md`). Reference data: `res://items/characters/apprentice/apprentice_data.tres`. Local template: `references/examples/templates/character_data.tres`.

## Additional fields — `res://items/characters/character_data.gd`

```text
wanted_tags = [ "xp_gain" ]
banned_item_groups = [ ]      # keys of ItemService.item_groups, e.g. "harvesting", "melee_damage"
banned_items = [ ]
banned_upgrades = [ ]
banned_meca_stats = [ ]
banned_consumables = [ ]
starting_weapons = [ <WeaponData>, … ]   # STARTING-CHOICE pool, not auto-granted
starting_items = [ <ItemData>, … ]       # STARTING-CHOICE pool, not auto-granted
required_item_set = ""        # "" = base game; otherwise an UpdateData id
```

### Starting gear: choice pools vs automatic grants

`starting_weapons` and `starting_items` are **choice pools** shown on the starting-equipment screen;
only entries in `ProgressData.weapons_unlocked` / `items_unlocked` are offered. They do not grant
gear automatically.

For fixed automatic starting gear, add an `Effect` to the character's `effects` with:

```text
key = "<item_id or weapon_id>"
custom_key = "starting_item"       # or "starting_weapon"
storage_method = 1                 # KEY_VALUE
value = 1                          # count
```

`RunData.add_starting_items_and_weapons()` consumes those pairs after the starting screen. A locked
item in a choice pool is filtered out of the screen; automatic effects bypass that pool. Full
details and local examples: the `brotato-progression` skill.

Plus the inherited fields, notably `effects` (a character's stat bonuses/penalties and mechanics are `Effect` resources) and `item_appearances` (eyes/mouth/robe **overlay** sprites; the base body is the potato texture — see `references/character-visuals.md`).

## Visuals — icon vs body

- `icon` is the menu/selection icon only.
- `item_appearances` (with `is_character_appearance = true`) are overlay sprites on the
  base potato body in both the run and the selection preview.
- Replacing the body needs extensions of `res://entities/units/player/player.gd` and
  `res://ui/menus/ingame/character_panel_ui.gd`; the preview must restore the default
  texture when another character is selected. Full recipe and local examples:
  `references/character-visuals.md`.
- The shadow (`Animation/Shadow` in-game, `Character/Shadow` in the preview) uses the
  body silhouette texture by default. Swap and restore it together with the body, or the
  character keeps the potato-shaped shadow.
- For a larger body, upscale the texture asset; the player `AnimationPlayer` animates
  `Animation/Sprite:scale` and `Animation:scale`, so runtime node scale is overwritten.

## Example — Apprentice (excerpt)

```text
my_id = "character_apprentice"
unlocked_by_default = false
can_be_looted = true
icon = <Texture>
name = "CHARACTER_APPRENTICE"
tier = 0
value = 1
effects = [ <apprentice_effect_2.tres>, …, <apprentice_effect_6.tres> ]
item_appearances = [ <eyes_appearance>, <mouth_appearance>, <robe_appearance> ]
wanted_tags = [ "xp_gain" ]
banned_item_groups = [ ]
banned_items = [ ]
banned_upgrades = [ ]
banned_meca_stats = [ ]
banned_consumables = [ ]
starting_weapons = [ <wrench_data.tres>, <knife_data.tres>, … ]   # choice pool; the player picks on the start screen
starting_items = [ ]
required_item_set = ""
```

## Design notes

- **Starting weapons/items are choice pools**: the starting-equipment screen offers the unlocked entries; the player picks (Apprentice lists ~29 weapons). Include 4+ to give variety; a single entry gives a fixed choice, not an automatic grant. Automatic gear needs `starting_item`/`starting_weapon` effects with `storage_method = KEY_VALUE` (see the `brotato-progression` skill).
- **Effects** are plain `Effect` resources; a plain stat modifier needs no code. Custom mechanics use `Effect` subclasses (see the `brotato-effects` skill).

### Vanilla balance extremes (design against these)

Positive outliers: Ranger +50 range, Hunter +100 range, One Armed +200 attack speed, Sick +25 lifesteal, Speedy +30 speed, Ghost +30 dodge.

Negative outliers: Chunky −100 lifesteal, Pacifist −100% damage, Lucky −60% attack speed, Ghost −100 armor, Brawler −50 range / −50 ranged damage, Crazy −30% dodge, Mage has removed old penalties (since 0.8), Doctor −100% attack speed, Artificer −100% damage, Saver/Mutant −50% items price, Loud −95% harvesting.

A `convert_stat`-style effect (e.g. "+2 HP regeneration per −1% speed") must tolerate these large starting values, or the character will have absurd numbers.

## Traps

- **`unlocked_by_default = false` means the character is invisible until unlocked by a challenge.** This is the most common "my character doesn't appear" cause. Set `true` while developing.
- `name` is a translation key; add the `CHARACTER_<NAME>` row. The engine's win-challenge detection derives `chal_<suffix>` from this name key (not `my_id`); see the `brotato-progression` skill before adding a win challenge.
- Register the character and invalidate the character cache (`references/registration.md`).
- `item_appearances` may be empty, but that leaves the base potato body visible in the run and the preview; `icon` only changes UI icons. Use `references/character-visuals.md` for body replacement and scaling.
- A custom body needs both the player and character-panel extensions; remember to restore the default preview texture when switching characters.
