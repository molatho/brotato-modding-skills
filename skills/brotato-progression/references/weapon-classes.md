# Weapon classes and scaling stats

`WeaponData.sets` is an `Array` of `ItemSetData` resources. Assigning an existing class resource to a
weapon makes it count toward that class's set bonuses. Use the shared base-game resource; do not
recreate the class just to get the label.

## Base-game classes

Add an `ext_resource` for each class file and reference it from `WeaponData.sets`:

```text
[ext_resource path="res://items/sets/blunt/blunt_set_data.tres" type="Resource" id=7]
[ext_resource path="res://items/sets/precise/precise_set_data.tres" type="Resource" id=8]

[resource]
sets = [ ExtResource( 7 ), ExtResource( 8 ) ]
```

| Class (`ItemSetData.my_id`) | Resource path under `res://items/sets/` |
|---|---|
| `set_blade` | `blade/blade_set_data.tres` |
| `set_blunt` | `blunt/blunt_set_data.tres` |
| `set_elemental` | `fire/fire_set_data.tres` |
| `set_ethereal` | `ethereal/ethereal_set_data.tres` |
| `set_explosive` | `explosive/explosive_set_data.tres` |
| `set_gun` | `gun/gun_set_data.tres` |
| `set_heavy` | `heavy/heavy_set_data.tres` |
| `set_legendary` | `legendary/legendary_set_data.tres` |
| `set_medical` | `medical/medical_set_data.tres` |
| `set_medieval` | `medieval/medieval_set_data.tres` |
| `set_musical` | `musical/musical_set_data.tres` |
| `set_naval` | `naval/naval_set_data.tres` |
| `set_precise` | `precise/precise_set_data.tres` |
| `set_primitive` | `primitive/primitive_set_data.tres` |
| `set_support` | `support/support_set_data.tres` |
| `set_tool` | `tool/tool_set_data.tres` |
| `set_unarmed` | `unarmed/unarmed_set_data.tres` |

Multiple classes are allowed and are common (e.g. a weapon can be both `set_primitive` and
`set_tool`). Keep the same class assignment on every tier of a weapon family; each `WeaponData`
tier is its own resource with its own `sets` array.

`ItemSetData.challenges` is a separate array used for challenge registration; do not confuse it with
weapon class membership.

## Scaling stats

`WeaponStats.scaling_stats` is an `Array` of `[stat_id, multiplier]` pairs:

```text
scaling_stats = [ [ "stat_melee_damage", 1.0 ], [ "stat_attack_speed", 0.5 ] ]
```

A weapon can scale off non-damage stats. Base-game examples include:

- `stat_dodge` on Rail Gun tiers: `[["stat_ranged_damage", 0.8], ["stat_dodge", 0.3]]`
- `stat_engineering` and `stat_melee_damage` on Brick
- `stat_luck` on Lute, `stat_harvesting` on Sickle, `stat_max_hp` on Spoon, `stat_range` on Hiking
  Stick
- negative `stat_attack_speed` scaling on Mace
- `stat_curse` / `stat_evolution` on DLC weapons

Crit chance and dodge are valid engine stat keys; both go through the same scaling mechanism. The
multiplier is the stat's contribution per point, so check the absolute base values before choosing a
weight. Scaling uses `RunData.get_stat(stat_hash, player_index)`, so a stat affected by an
effectiveness modifier scales the weapon differently.

Local adapted WeaponStats reference:
`references/examples/weapons/example_scaling_stats.tres`.

## References

- The `brotato-content-authoring` skill's weapon schema covers the four-tier `WeaponData` chain,
  scenes, `weapon_id`, and `upgrades_into`.
- `references/stat-effectiveness.md` explains why a `+X%` effectiveness modifier changes what a
  scaling stat contributes.
