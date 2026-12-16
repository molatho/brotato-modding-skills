# Progression examples

Local reference resources adapted from the vanilla 1.2.0.6 data. They are templates to copy into a
mod and point at your own resources; the vanilla ids/icons/rewards are placeholders where noted.

| File | Adapted from | Purpose |
|---|---|---|
| `references/examples/challenges/chal_example_character.tres` | vanilla character-win `ChallengeData` (Farmer) | `chal_<character suffix>` shape, reward type/item, `CHAL_CHARACTER_DESC`. |
| `references/examples/starting/starting_item_effect.tres` | Farmer's automatic Garden effect | `starting_item` with `KEY_VALUE` and the item id as `key`. |
| `references/examples/starting/starting_weapon_effect.tres` | Archaeologist's automatic Whip effect | `starting_weapon` with `KEY_VALUE` and the weapon id as `key`. |
| `references/examples/effects/gain_stat_ranged_damage_effect.tres` | vanilla `StatGainsModificationEffect` | `+25%` ranged-damage effectiveness via `stat_displayed` / `stats_modified`. |
| `references/examples/weapons/example_scaling_stats.tres` | Rail Gun Tier I stats | `WeaponStats.scaling_stats` using ranged damage and dodge. |

The examples reference vanilla `res://` scripts/assets; in a mod, duplicate or replace those paths
using your own content/resources. `.tres` comments begin with `;` and are ignored by the loader.
