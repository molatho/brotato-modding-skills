# Item metadata conventions

These are the content-authoring conventions that most often look like arbitrary numbers. The fields
are on `ItemData` / `ItemParentData`; registration is covered by the `brotato-content-authoring`
skill.

## Unique items, tiers, and prices

| Field/convention | Meaning |
|---|---|
| `max_nb = 1` | A unique item: the player can own one copy. |
| `max_nb = -1` | Unlimited copies (the default `ItemData` value). |
| `max_nb = 0` | Excluded from the unlocked item offer pool. |
| `tier = 0` | Player-facing Tier I (the game displays no numeral). |
| `tier = 1` | Player-facing Tier II. |
| `tier = 2` | Player-facing Tier III. |
| `tier = 3` | Player-facing Tier IV. |
| `value` | Base shop price before wave/inflation/modifiers. |

Vanilla 1.2.0.6 observations for ordinary shop items (the internal value-1/turret entries are
excluded):

| Player tier | Engine `tier` | Typical `value` |
|---|---:|---|
| I | 0 | 15–30 (median 20) |
| II | 1 | 30–60 (median 45) |
| III | 2 | 50–85 (median 70) |
| IV | 3 | 90–130 (median 100) |

The `value` field is not the final shop price: `ItemService.get_value()` adds wave scaling and item
price effects on top. Use the band to keep the base price appropriate; set `max_nb = 1` for unique
items.

## "Damage" and the other stat ids

The engine's visible **Damage** stat is `stat_percent_damage`. `stat_damage` is a text/display key
used in effect templating, not the primary stat id. The other primary damage stats are separate:

| User-facing stat | Engine stat id |
|---|---|
| Max HP | `stat_max_hp` |
| Damage (all damage) | `stat_percent_damage` |
| Melee Damage | `stat_melee_damage` |
| Ranged Damage | `stat_ranged_damage` |
| Elemental Damage | `stat_elemental_damage` |
| Armor | `stat_armor` |
| Crit Chance | `stat_crit_chance` |
| Luck | `stat_luck` |
| Attack Speed | `stat_attack_speed` |
| HP Regeneration | `stat_hp_regeneration` |
| Lifesteal | `stat_lifesteal` |
| Dodge | `stat_dodge` |
| Engineering | `stat_engineering` |
| Range | `stat_range` |
| Speed | `stat_speed` |
| Harvesting | `stat_harvesting` |

Use these ids in `Effect.key`, `ItemData.tags`, character `wanted_tags`, and weapon
`scaling_stats`. The `brotato-content-authoring` item schema has the matching tags vocabulary and
vanilla examples.

`unlocked_by_default = false` hides an item until an unlock; that is expected for a challenge reward.
Set it `true` while developing so the item appears in the shop.

## Quick example

```text
my_id = "item_my_thing"
name = "ITEM_MY_THING"
tier = 1                 # Player Tier II
value = 45               # typical Tier II base price
max_nb = 1               # unique
unlocked_by_default = false
tags = [ "stat_max_hp", "stat_percent_damage" ]
```

## References

- `brotato-content-authoring` skill: `item-schema` / registration details for the same fields.
- `references/stat-effectiveness.md`: `+X%` effectiveness is not a flat stat.
- `references/weapon-classes.md`: classes and weapon scaling stats.
