---
name: brotato-effects
description: Author Brotato stat and mechanic effects using the vanilla effect system — pick from 209 existing effect keys, set key/custom_key/storage_method/effect_sign, reuse Effect subclasses, distinguish flat stats from gain_stat effectiveness pseudo-stats, and write a custom Effect subclass only when no vanilla key has a reader. Use when modifying a stat, adding an item/weapon/character effect, modeling "+X% damage effectiveness", formatting tooltip arguments, or when a chosen effect key silently does nothing.
---

# Brotato Effects

Most "mechanics" in Brotato are data: an item, weapon or character carries an `Array[Effect]` and the game interprets each by its `key`. Work through the ladder before writing code.

## When to use

- The user wants "an item that increases X" or "a mechanic that does Y".
- A new content `.tres` needs its effects.
- An effect key appears to be ignored.

## Decision ladder (always try in order)

1. **An existing `effect.gd` key** already does it — search `references/effect-keys.md` and the game's `res://singletons/`, `res://effects/`. Most requests end here.
2. **A vanilla `Effect` subclass** implements it — grep `res://effects/items/*.gd` and `res://effects/weapons/*.gd` (~80 subclasses). A local example custom subclass is in `references/examples/custom_effect_example.gd`.
3. **Only then** write a custom `Effect` subclass (or add a new key that some code reads).

An unknown `key` with no reader is a **silent no-op**.

## Effect fields — `res://items/global/effect.gd`

```gdscript
enum Sign { POSITIVE, NEGATIVE, NEUTRAL, FROM_VALUE, FROM_ARG, OVERRIDE, EVOLUTION_MECA, EVOLUTION_MUTANT }
enum StorageMethod { SUM, KEY_VALUE, REPLACE, APPEND_KEY, APPEND_KEY_VALUE }

export(String) var key := ""            # stat key, or a custom mechanic key
export(String) var text_key := ""       # translation key for the description
export(int) var value := 0
export(String) var custom_key := ""     # alternate mechanic key
export(StorageMethod) var storage_method = StorageMethod.SUM
export(Sign) var effect_sign = Sign.FROM_VALUE
export(Array, Resource) var custom_args
```

- `key` names a stat/effect key (`stat_max_hp`, `bounce`, …) or the identifier a custom effect reads.
- `custom_key` lets you name a custom mechanic while keeping a fallback stat in `key` (vanilla Anvil: `custom_key = upgrade_random_weapon`, `key = stat_armor`).
- `storage_method` — `SUM` accumulates, `REPLACE` overrides the run value; `KEY_VALUE` / `APPEND_*` are for keyed structures.
- `effect_sign` — tooltip sign; `FROM_VALUE` (3) is right for almost everything.
- `text_key` — description template; `[EMPTY]` hides the line.
- `custom_args` — `CustomArg` resources for extra tooltip args (Esty's Couch).
- `get_args(player_index: int) -> Array` returns values substituted into `{0}`, `{1}`, …; the default `effect.gd` returns the value and the translated key (`[str(value), tr(key.to_upper())]`). `get_args_tool()` is the tooltip-composition variant.

## Plain stat modifier `.tres` (no code)

```text
script = ExtResource( 1 )   # res://items/global/effect.gd
key = "stat_max_hp"
text_key = ""
value = 8
custom_key = ""
storage_method = 0          # SUM
effect_sign = 3             # FROM_VALUE
custom_args = [ ]
```

This is the vanilla Acid `+8 Max HP` effect.

## Stat effectiveness is a pseudo-stat (`gain_*`)

A flat `+X` stat and a `+X%` effectiveness modifier are different effects:

- Flat: `key = "stat_ranged_damage"`, `storage_method = SUM`.
- Effectiveness: `StatGainsModificationEffect` (`res://effects/items/stat_gains_modification_effect.gd`)
  writes `value` into `gain_<stat>` for every entry in `stats_modified`. `RunData.get_stat_gain()`
  reads `gain_<stat>` as `1 + value/100`, and `RunData.get_stat()` multiplies the stat by that gain.
  The player-facing phrase "+25% Ranged Damage effectiveness" is this mechanism, not flat +25
  Ranged Damage.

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

`stat_displayed` is the tooltip/translation key; `stats_modified` uses actual stat ids (for the
visible "Damage" stat, those start with `stat_percent_damage`, while `stat_displayed` is often
`stat_damage`). The underlying storage can also be a plain `Effect` with
`key = "gain_stat_ranged_damage"` and `SUM`; prefer the vanilla subclass because it builds the gain
keys and tooltip arguments. Full table, multi-stat Damage example, and verification:
`brotato-progression` skill's stat-effectiveness reference. The 13 generated `gain_stat_*` hooks are
the ones `StatGainsModificationEffect` writes; ordinary flat effects use the `stat_*` key itself.

## Custom effect subclass

```gdscript
tool
extends "res://items/global/effect.gd"

export(int) var some_count = 1

static func get_id() -> String:
    return "my_effect"

func get_args(player_index: int) -> Array:
    return [str(value), tr(key.to_upper()), str(some_count)]

func get_args_tool() -> Array:
    return [str(value), tr(key.to_upper()), str(some_count)]

func serialize() -> Dictionary:
    var serialized = .serialize()
    serialized.some_count = some_count
    return serialized

func deserialize_and_merge(serialized: Dictionary) -> void:
    .deserialize_and_merge(serialized)
    if serialized.has("some_count"):
        some_count = serialized.some_count
```

Local example: `references/examples/custom_effect_example.gd` (+ `.tres`) shows `apply` / `unapply` and `_generate_hashes` too. Point the `.tres` at your script via `script = ExtResource(...)`, give it a `text_key` using `{0}`, `{1}`, …, and see `EffectWithSubEffects` (`res://items/global/effect_with_sub_effects.gd`) for composites. Register any new key/metadata with the content registration step.

## Text and tooltips

- Strings come from `res://resources/translations/translations.csv` via `Text.text(key, args, arg_signs)`.
- Add rows for every `name` / `text_key` you use.
- Sign/percent rendering per key: `Text.keys_needing_operator`, `Text.keys_needing_percent` (merge entries at registration).
- BBCode is limited to `[color=…]`, `[img=…]`, `\n`; no `[b]`/`[i]`. Text/translation details are in the `brotato-ui-modding` skill.

## Verification

- Grep the key across `res://singletons/` and `res://effects/`; if nothing reads it, it does nothing.
- DebugService → `Add All Items` / `Debug Items`, then hover the item and read the tooltip.
- For weapons, check the stats tooltip reflects `scaling_stats`.
- For custom `Effect` behavior that only runs during gameplay (summons, triggered effects, runtime state), use `brotato-test-and-publish`'s `launch_test --playtest`; `--smoke` only checks content registration/unlock state.

## Pitfalls

- Inventing a `key` that nothing reads.
- Confusing `value` units (flat stat points vs percent vs boolean 0/1 vs count).
- Forgetting the translation row or the `text_key` → raw key shown.
- Writing a custom subclass when a vanilla one already exists (check first).
- Forgetting to register a new key in the relevant `RunData`/`Text` dictionaries.

## References

- `references/examples/README.md` — local custom-effect script and `.tres` reference files.
- `references/effect-model.md` — full Effect semantics, enum values, Acid example, custom subclass guidance, text hooks.
- `references/effect-keys.md` — all 209 keys (16 primary stats + 180 effect keys) with reader-probing advice.
