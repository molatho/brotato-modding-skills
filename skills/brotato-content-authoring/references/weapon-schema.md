# Weapon schema

Reference data: `res://weapons/melee/awl/` and `res://weapons/ranged/<name>/`. Local templates: `references/examples/templates/weapon_data.tres`, `references/examples/templates/weapon_stats.tres`.

## Per-tier layout

```
weapons/melee/<name>/
├── <name>.tscn
├── <name>.png, <name>_icon.png
├── 1/  <name>_data.tres   <name>_stats.tres   <name>_effect_0.tres
├── 2/  <name>_2_data.tres …
├── 3/  <name>_3_data.tres …
└── 4/  <name>_4_data.tres …
```

Weapons observed in content packs follow the same pattern under `content/weapons/melee/<name>/`.

## `WeaponData` fields — `res://items/global/weapon_data.gd`

Inherits all `ItemParentData` fields (see `references/item-schema.md`), plus:

```gdscript
enum Type { MELEE, RANGED }
export(Type) var type := Type.MELEE          # 0 melee, 1 ranged
export(String) var weapon_id = ""            # stable id shared across tiers, e.g. weapon_awl
export(Array, Resource) var sets             # item sets
export(PackedScene) var scene                # the weapon node
export(Resource) var stats                   # WeaponStats
export(Resource) var upgrades_into           # next-tier WeaponData (or null for tier 4)
```

`previous_upgrade` is filled in by the game for you:
`for weapon in get_weapons(): if weapon.upgrades_into != null: weapon.upgrades_into.previous_upgrade = weapon`
— you do not author it.

Example (`awl_data.tres`, tier 1):

```text
script = ExtResource( 1 )
my_id = "weapon_awl_1"
unlocked_by_default = true
can_be_looted = true
icon = ExtResource( 2 )
name = "WEAPON_AWL"
tier = 0
value = 15
effects = [ <awl_effect_0.tres> ]
tracking_text = ""
is_lockable = true
unlock_codex_descr_after_get_it = 1
is_cursed = false
curse_factor = 0.0
is_meca = false
is_mutant = false
weapon_id = "weapon_awl"
type = 0
sets = [ <primitive_set_data.tres>, <tool_set_data.tres> ]
scene = ExtResource( 4 )
stats = ExtResource( 3 )
upgrades_into = <awl_2_data.tres>
```

## `WeaponStats` fields — `res://weapons/weapon_stats/weapon_stats.gd`

```gdscript
export(int) var cooldown := 60                 # TICKS @ 60/sec — 60 == 1 attack/sec
export(int) var damage := 1
export(float, 0.0, 1.0, 0.05) var accuracy = 1.0
export(float, 0.0, 1.0, 0.01) var crit_chance = 0.03
export(float) var crit_damage = 1.5
export(int, 0, 10000) var min_range := 0
export(int, 0, 10000) var max_range := 150
export(int, -10000, 10000) var knockback := 0
export(float, 0.0, 1.0, 0.05) var knockback_piercing := 0.0
export(bool) var can_have_positive_knockback := true
export(bool) var can_have_negative_knockback := false
export(float, 0.0, 1.0, 0.1) var effect_scale := 1.0
export(Array, Array) var scaling_stats = [["stat_melee_damage", 1.0]]
export(float, 0, 1.0, 0.01) var lifesteal := 0.0
export(Array, Resource) var shooting_sounds
export(int) var sound_db_mod = -5
export(bool) var is_healing = false
export(Resource) var custom_on_cooldown_sprite = null
export(int, 0, 1000) var recoil := 25
export(float, 0.01, 0.2) var recoil_duration := 0.1
export(int) var additional_cooldown_every_x_shots = -1
export(float) var additional_cooldown_multiplier := -1.0
export(int) var speed_percent_modifier := 0
export(bool) var can_shoot_without_target := false
```

- `sets` is an `Array[ItemSetData]`. Assign existing base-game class resources rather than recreating them: `res://items/sets/primitive/primitive_set_data.tres`, `blunt/blunt_set_data.tres`, `precise/precise_set_data.tres`, `blade`, `elemental` (`fire/fire_set_data.tres`), `explosive`, `gun`, `heavy`, `medical`, `medieval`, `musical`, `naval`, `support`, `tool`, `unarmed`, `ethereal`, `legendary`. A weapon may belong to several classes, and every tier should keep the same class set. See the `brotato-progression` skill for the full table.
- `scaling_stats` is `Array[Array]` of `[stat_key_string, multiplier]`. It is not limited to damage stats: base-game weapons scale off dodge (Rail Gun), engineering, luck, harvesting, max HP, armor, range, attack speed (including negative weights), curse, and evolution. Crit chance is also a valid engine stat key for scaling; verify the weapon tooltip and runtime damage. See the `brotato-progression` skill.
- Melee/ranged divergence: `weapons/weapon_stats/melee_weapon_stats.gd`, `ranged_weapon_stats.gd`; behaviour lives in `WeaponShootingBehavior` subclasses under `weapons/shooting_behaviors/`.
- `increase_projectile_speed_with_range` is used by flamethrower-style weapons (search `weapon_service.gd`).

## Cooldown is ticks

60 ticks per second. `cooldown = 60` ⇒ one attack per second. `= 30` ⇒ two per second. Attack-speed modifiers move the effective cooldown off the tick grid (the "attack speed breakpoints" problem).

## Tier chaining

- Tier 0..3 (player T1..T4) each get their own `_data.tres`; `upgrades_into` points forward, tier 4 has none.
- `weapon_id` stays constant across tiers; `my_id` changes per tier.

## Costs (vanilla reference)

| Tier | Min | Max | If the weapon starts at T2 | If the weapon starts at T3 |
|---|---|---|---|---|
| 1 | 10 | 20 | — | — |
| 2 | 22 | 39 | 56 | — |
| 3 | 45 | 74 | 103 | 144 |
| 4 | 91 | 149 | 207 | 289 |

## Checklist

- All four tier `.tres` files + effects + stats exist and are linked through `upgrades_into`.
- A `.tscn` exists for the weapon node and is referenced by `scene`.
- `name` translation key exists; `WEAPON_<NAME>` convention.
- Weapon registered + caches invalidated (`references/registration.md`).

## Traps

- Cooldown written in seconds (e.g. `1.0`) makes an almost inert weapon; it must be an int ≥ 1 in ticks.
- `type` must match the directory (`melee/` vs `ranged/`) and the scene's behaviour.
- Missing `weapon_id` breaks tier/upgrade lookups.
