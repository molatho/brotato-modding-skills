# The Effect model

Most "mechanics" in Brotato are **data, not code**: an item/weapon/character carries an `Array[Effect]`, and the game interprets each one by its `key`. Read `res://items/global/effect.gd` and the vanilla effect subclasses before inventing anything.

## `Effect` — `res://items/global/effect.gd`

```gdscript
class_name Effect
extends Resource

enum Sign { POSITIVE, NEGATIVE, NEUTRAL, FROM_VALUE, FROM_ARG, OVERRIDE, EVOLUTION_MECA, EVOLUTION_MUTANT }
enum StorageMethod { SUM, KEY_VALUE, REPLACE, APPEND_KEY, APPEND_KEY_VALUE }

export(String) var key := ""                                  # stat key, or a custom mechanic key
export(String) var text_key := ""                             # translation key for the description
export(int) var value := 0
export(String) var custom_key := ""                           # alternate mechanic key
export(StorageMethod) var storage_method = StorageMethod.SUM
export(Sign) var effect_sign := Sign.FROM_VALUE
export(Array, Resource) var custom_args
```

Numeric values in `.tres`:

- `storage_method`: `SUM = 0`, `KEY_VALUE = 1`, `REPLACE = 2`, `APPEND_KEY = 3`, `APPEND_KEY_VALUE = 4`
- `effect_sign`: `POSITIVE = 0`, `NEGATIVE = 1`, `NEUTRAL = 2`, `FROM_VALUE = 3`, `FROM_ARG = 4`, `OVERRIDE = 5`, `EVOLUTION_MECA = 6`, `EVOLUTION_MUTANT = 7`

## Semantics

- **`key`** — either a stat/effect key (`stat_max_hp`, `bounce`, `harvesting_growth`) or the identifier a custom effect class reads.
- **`custom_key`** — lets you name a custom mechanic while still declaring a fallback stat in `key`. Example: vanilla Anvil uses `custom_key = upgrade_random_weapon` and `key = stat_armor` (if it cannot upgrade a weapon, it grants Armor instead).
- **`storage_method`** — `SUM` accumulates the value; `REPLACE` overrides the run's value; `KEY_VALUE` / `APPEND_*` are for keyed structures.
- **`effect_sign`** — controls the `+`/`−` shown in the tooltip. `FROM_VALUE` (3) is correct for almost everything; `NEUTRAL` (2) suppresses the sign.
- **`text_key`** — the description template. `[EMPTY]` hides the description line.
- **`custom_args`** — `CustomArg` resources that format extra tooltip arguments (e.g. Esty's Couch's "+2 HP Regeneration for every -1% Speed you have").
- **`get_args(player_index: int) -> Array`** — returns the values substituted into `{0}`, `{1}`, … in the translation string. The default `effect.gd` returns two: `[str(get_applied_value(player_index)), tr(key.to_upper())]`. The tooltip-only variant is `get_args_tool() -> Array`, returning `[str(value), tr(key.to_upper())]`.

## Stat gains (`gain_*`) are effectiveness pseudo-stats

`RunData.get_stat_gain(stat_hash)` looks up `gain_<stat>` in the player effects and returns
`1 + value/100`; `RunData.get_stat` multiplies the flat stat by that. `StatGainsModificationEffect`
(`res://effects/items/stat_gains_modification_effect.gd`) writes those keys from its
`stats_modified` array, using `value` as the percentage and `stat_displayed` as the tooltip's stat
label. A flat stat effect (`key = "stat_ranged_damage"`, `SUM`) and a `+25%` effectiveness effect
(`StatGainsModificationEffect`, `stats_modified = ["stat_ranged_damage"]`) are different things.
For "Damage" effects, `stat_displayed` is typically `stat_damage`, while `stats_modified` uses
`stat_percent_damage` plus the damage-category keys. See the `brotato-progression` skill's
stat-effectiveness reference for the full table and example.

## Concrete vanilla instance — Acid's "+8 Max HP"

`res://items/all/00_base_game/acid/acid_effect_1.tres`:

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

## Decide before writing code

1. **Does a `key` already do this?** Search the key registry (`references/effect-keys.md`) and the vanilla code.
2. **Does a vanilla `Effect` subclass implement it?** Grep `res://effects/items/*.gd` and `res://effects/weapons/*.gd`.
3. **Only then** write a custom `Effect` subclass (or add a new key with a reader).

Vanilla has ~80 subclasses in `res://effects/items/`: `burn_chance_effect.gd`, `class_bonus_effect.gd`, `convert_stat_effect.gd`, `gain_stat_for_every_stat_effect.gd`, `projectile_effect.gd`, `structure_effect.gd`, `stat_gains_modification_effect.gd`, `stat_cap_effect.gd`, `swap_max_min_stat_effect.gd`, `turret_effect.gd` and more. Read them first — the odds the needed effect exists are high. (Some older wiki names, e.g. `stat_effect.gd`, `unique_weapon_effect.gd`, `tier_effect.gd`, are not present in the current `effects/` tree — verify by listing the folder rather than trusting the wiki.)

## Writing a custom effect

Local reference: `references/examples/custom_effect_example.gd` (with `.tres`), modelled on `gain_stat_for_every_stat_effect.gd`.

```gdscript
# anywhere on res://, e.g. res://mods-unpacked/.../effects/my_effect.gd
tool
extends "res://items/global/effect.gd"

export(int) var some_count = 1

static func get_id() -> String:
    return "my_effect"                         # stable id used for serialisation

func apply(player_index: int) -> void:         # apply to run state
    var effects = RunData.get_player_effects(player_index)
    effects[Keys.some_key_hash] += value

func unapply(player_index: int) -> void:       # undo on removal
    var effects = RunData.get_player_effects(player_index)
    effects[Keys.some_key_hash] -= value

func get_args(player_index: int) -> Array:     # tooltip args {0}, {1}, …
    return [str(value), tr(key.to_upper())]

func get_args_tool() -> Array:
    return [str(value), tr(key.to_upper())]

func serialize() -> Dictionary:                # persist extra fields in saves
    var serialized = .serialize()
    serialized.some_count = some_count
    return serialized

func deserialize_and_merge(serialized: Dictionary) -> void:
    .deserialize_and_merge(serialized)
    if serialized.has("some_count"):
        some_count = serialized.some_count
```

- Point the effect `.tres` at your subclass via `script = ExtResource(...)`.
- Set `text_key` to a translation string using `{0}`, `{1}`, …
- Register any new key or metadata with the content framework / registration step.
- `EffectWithSubEffects` (`res://items/global/effect_with_sub_effects.gd`) exists for composite effects.
- Override `_generate_hashes()` if you add another key/id field (call `._generate_hashes()` first and hash it with `Keys.generate_hash`).
- Descriptions are produced by `get_text(player_index, colored)` from `get_args`; `get_args_tool()` is the variant used when composing tooltips (e.g. `effect_with_sub_effects.gd` calls it).

## Text rendering hooks

- Descriptions are `Text.text(key, args, arg_signs)` lookups from `res://resources/translations/translations.csv`.
- Per-key sign and percent rendering: `Text.keys_needing_operator` and `Text.keys_needing_percent` (dictionaries keyed by translation key). Add entries by merging into them at registration.
- Untranslated keys fall back; add the row for every `text_key` and `name` you use.

## Verifying an effect works

- Grep for the key in `res://singletons/` and `res://effects/` — if nothing reads it, the effect is a silent no-op.
- In game, DebugService → `Add All Items` / `Debug Items` and hover the item; the tooltip shows `get_args()` rendering.
- `tracking_text` on the owning item if the effect accumulates over a wave.
