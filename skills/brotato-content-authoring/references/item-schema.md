# Item schema

Content is `Resource` / `.tres`, never JSON. An item is a chain of resources: `ItemData` → `Array[Effect]` → optional `ItemAppearanceData`.

Reference data: `res://items/all/00_base_game/acid/` (`acid_data.tres`, `acid_effect_*.tres`, `acid_appearance.tres`). Local templates: `references/examples/templates/item_data.tres`, `references/examples/templates/item_effect_stat.tres`.

## `ItemParentData` fields — `res://items/global/item_parent_data.gd`

```gdscript
class_name ItemParentData
extends Resource

export(String) var my_id = ""
export(bool) var unlocked_by_default = false
export(bool) var can_be_looted = true
export(Texture) var icon
export(String) var name = ""                  # TRANSLATION KEY, e.g. ITEM_MY_THING
export(Tier) var tier = Tier.COMMON
export(int) var value = 1
export(Array, Resource) var effects
export(String) var tracking_text = ""
export(bool) var is_lockable := true
export(int) var unlock_codex_descr_after_get_it := 1
export(bool) var is_cursed := false
export(float) var curse_factor := 0.0
export(bool) var is_meca := false
export(bool) var is_mutant := false
export(String) var required_dlc_stat = ""
var my_id_hash: int = Keys.empty_hash           # computed, not authored
var is_locked := false
```

## `ItemData` adds — `res://items/global/item_data.gd`

| Field | Notes |
|---|---|
| `max_nb` | max copies; `-1` = unlimited |
| `item_appearances` | `Array[ItemAppearanceData]` (optional cosmetic variants) |
| `tags` | drives shop weighting/synergies — see below |
| `minimum_difficulty` | 0-based danger level gate |

## `Tier` enum — `res://items/global/tier.gd`

```gdscript
enum { DANGER_0 = -1, COMMON = 0, UNCOMMON = 1, RARE = 2, LEGENDARY = 3,
       DANGER_4 = 4, DANGER_5 = 5, NIGHTMARE = 6 }
```

`tier` is 0-indexed: `tier = 0` is what players call "Tier 1".

## Example — vanilla Acid

`acid_data.tres`:

```text
script = ExtResource( 1 )                # res://items/global/item_data.gd
my_id = "item_acid"
unlocked_by_default = true
can_be_looted = true
icon = ExtResource( 2 )
name = "ITEM_ACID"
tier = 1
value = 65
effects = [ <acid_effect_1.tres>, <acid_effect_2.tres>, <acid_effect_3.tres> ]
tracking_text = ""
is_lockable = true
unlock_codex_descr_after_get_it = 1
is_cursed = false
curse_factor = 0.0
is_meca = false
is_mutant = false
required_dlc_stat = ""
max_nb = -1
item_appearances = [ <acid_appearance.tres> ]
tags = [ "stat_max_hp" ]
minimum_difficulty = 0
```

`acid_effect_1.tres` (+8 Max HP):

```text
script = ExtResource( 1 )                # res://items/global/effect.gd
key = "stat_max_hp"
text_key = ""
value = 8
custom_key = ""
storage_method = 0                       # SUM
effect_sign = 3                          # FROM_VALUE
custom_args = [ ]
```

For plain stat modifiers no code is needed. For custom mechanics see the `brotato-effects` skill.

## Tags vocabulary

Stats: `stat_armor`, `stat_attack_speed`, `stat_crit_chance`, `stat_dodge`, `stat_elemental_damage`, `stat_engineering`, `stat_harvesting`, `stat_hp_regeneration`, `stat_lifesteal`, `stat_luck`, `stat_max_hp`, `stat_melee_damage`, `stat_percent_damage`, `stat_range`, `stat_ranged_damage`, `stat_speed`.

Misc: `economy`, `exploration`, `explosive`, `less_enemies`, `less_enemy_speed`, `more_enemies`, `pickup`, `saving`, `stand_still`, `xp_gain`.

## Shop-price bands (vanilla reference)

| Tier (player language) | `tier` value | Min | Max |
|---|---|---|---|
| 1 | 0 | 8 | 30 |
| 2 | 1 | 35 | 65 |
| 3 | 2 | 50 | 100 |
| 4 | 3 | 80 | 130 |

Pick a `value` inside the band for your tier or the shop will look mispriced.

## Checklist

- `my_id` = `item_<snake_case>`; `my_id_hash` assigned at registration.
- `name` is a translation key, and a matching CSV row exists.
- Effect `.tres` files exist for every entry in `effects`.
- `tags` chosen from the vocabulary above.
- Item registered + caches invalidated (`references/registration.md`).

## Traps

- Setting `unlocked_by_default = false` hides the item until unlocked; set `true` while developing.
- An effect `key` with no reader is a silent no-op.
- Forgetting registration/invalidation makes the item invisible even though the `.tres` is valid.
