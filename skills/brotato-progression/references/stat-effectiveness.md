# Stat effectiveness (the gain_stat_* pseudo-stats)

There are two different ways to change a stat:

1. **Flat/ordinary modifier** — an `Effect` with `key = "stat_ranged_damage"` and
   `storage_method = SUM`. It adds points to the stat itself.
2. **Effectiveness modifier** — the pseudo-stat `gain_stat_ranged_damage` (or another `gain_<stat>`
   key). `RunData.get_stat_gain()` turns it into a multiplier on all points of that stat.

The player-facing wording "+25% Ranged Damage effectiveness" is the second mechanism. It is not a flat
+25 Ranged Damage.

## Calculation

`RunData.get_stat()` is:

```gdscript
func get_stat(stat_hash: int, player_index: int) -> float:
    return get_player_effect(stat_hash, player_index) * get_stat_gain(stat_hash, player_index)
```

and `get_stat_gain()` is:

```gdscript
func get_stat_gain(stat_hash: int, player_index: int) -> float:
    var effect_hash = Keys.generate_hash("gain_" + Keys.hash_to_string[stat_hash])
    var effects = get_player_effects(player_index)
    if not effects.has(effect_hash):
        return 1.0
    return (1.0 + (effects[effect_hash] / 100.0))
```

So a `+25` value in `gain_stat_ranged_damage` multiplies the ranged-damage stat by `1.25` (and does
so on every subsequent calculation while the effect is active). The pseudo-stat keys are initialized
in `PlayerRunData.init_effects()` and are not part of the visible primary-stat list.

## The vanilla effect resource

The content-facing class is `StatGainsModificationEffect`
(`res://effects/items/stat_gains_modification_effect.gd`). Its `apply()` prepends `gain_` to every
entry in `stats_modified`:

```gdscript
for stat in stats_modified:
    effects[Keys.generate_hash("gain_" + stat)] += value
```

A ready-to-copy ranged-damage effectiveness effect:

```text
script = ExtResource( 1 )          # res://effects/items/stat_gains_modification_effect.gd
key = "effect_increase_stat_gains"
text_key = ""
value = 25
custom_key = ""
storage_method = 0                 # SUM
effect_sign = 3                    # FROM_VALUE
custom_args = [ ]
stat_displayed = "stat_ranged_damage"
stats_modified = [ "stat_ranged_damage" ]
```

Local adapted example:
`references/examples/effects/gain_stat_ranged_damage_effect.tres`.

The same class can modify several stats at once. For the visible "Damage" stat, vanilla effects use
`stat_displayed = "stat_damage"` (a display/text key) and a list whose actual engine keys start with
`stat_percent_damage`:

```text
stat_displayed = "stat_damage"
stats_modified = [ "stat_percent_damage", "stat_ranged_damage", "stat_melee_damage",
                   "stat_elemental_damage", "piercing_damage", "explosion_damage",
                   "bounce_damage", "damage_against_bosses" ]
```

Those `piercing_damage`/`explosion_damage` entries are real `gain_*` keys too; `StatGainsModificationEffect`
generates `gain_piercing_damage`, `gain_explosion_damage`, etc. Confirm the resulting key exists in
the game before using an unusual stat name.

A plain `Effect` with `key = "gain_stat_ranged_damage"`, `storage_method = SUM`, and value `25` can
also be used (that is the underlying storage); however, the vanilla content uses
`StatGainsModificationEffect` because it centralizes the stat list and tooltip formatting. Prefer the
vanilla subclass when authoring content.

## Tooltip behavior

`StatGainsModificationEffect.get_args()` returns:

```gdscript
[tr(stat_displayed.to_upper()), str(abs(value))]
```

`Text.keys_needing_percent` marks `effect_increase_stat_gains` / `effect_reduce_stat_gains` as percent
values. Set `stat_displayed` to the stat's display key (e.g. `stat_ranged_damage`, or `stat_damage` for
the aggregate Damage stat). Use a negative `value` for a reduction. `effect_sign` is only the tooltip
sign; the calculation uses the raw value.

## When to use which

| Request | Use |
|---|---|
| "+10 Ranged Damage" | Plain `Effect`, `key = "stat_ranged_damage"`, `value = 10`, `SUM` |
| "+25% Ranged Damage effectiveness" | `StatGainsModificationEffect`, `stats_modified = ["stat_ranged_damage"]`, `value = 25` |
| "+25% Damage effectiveness" | `StatGainsModificationEffect` with `stat_displayed = "stat_damage"` and the `stat_*`/damage-category keys in `stats_modified` |
| "Double value of Damage stat" | A custom effect that reads/writes `gain_stat_percent_damage` or uses the existing double-value pattern; inspect the relevant vanilla subclass first |

The `brotato-effects` skill is the decision ladder for ordinary effects and custom subclasses. Use
that skill's `Effect` fields for storage/hash behavior, and this reference for the effectiveness
pseudo-stat.

## Verification

- Add the effect to an item/character, then read `RunData.get_stat_gain(Keys.generate_hash("stat_ranged_damage"), 0)`;
  it should return `1.25` for a `+25` effect.
- Check the tooltip: the value should render with a percent because of the stat-gain text metadata.
- Use a gameplay `playtest` if the effect is part of a runtime path; `smoke` only proves registration.
- `RunData.get_stat()` caches/uses stat effects; a tooltip alone may not show the multiplier if the
  stat is not currently used by a weapon. Use a weapon with `scaling_stats` for the stat when testing.
