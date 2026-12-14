# Text, tooltips, and BBCode

Brotato descriptions are RichTextLabel strings rendered from translation keys. Vanilla supports only a subset of BBCode.

## Supported markup

| Feature | Support | Notes |
|---|---|---|
| `[color=#00ff00]text[/color]` | yes | named colours also work (`red`) |
| `[img=20x20]res://path.png[/img]` | yes | size scales with the font-size setting (16×16 at 80%, 25×25 at 125%) |
| `\n` | yes | line break |
| `[b]`, `[i]` | **no** | vanilla game does not support bold/italic |
| `[img]` with `get_scaling_stat_text` | yes | generates the BBCode for scaled stat icons |

`[EMPTY]` as an `Effect.text_key` hides the description line for that effect.

## Colour constants

In `res://singletons/utils.gd`:

| Constant | Value | Use |
|---|---|---|
| `Utils.POS_COLOR_STR` | `#00ff00` | positive numbers |
| `Utils.NEG_COLOR_STR` | `red` | negative numbers |
| `Utils.GRAY_COLOR_STR` | `#555555` | greyed text |
| `Utils.GOLD_COLOR` | `#76ff76` | materials |
| `Utils.SECONDARY_FONT_COLOR` | `#eae2b0` | secondary font |

Item tier colours in `ItemService`:

| Tier | Constant | Value |
|---|---|---|
| 1 (Common) | — | white in-game |
| 2 (Uncommon) | `ItemService.TIER_UNCOMMON_COLOR` | `#4a9bd1` |
| 3 (Rare) | `ItemService.TIER_RARE_COLOR` | `#ad5aff` |
| 4 (Legendary) | `ItemService.TIER_LEGENDARY_COLOR` | `#ff3b3b` |

## Stat icons

Vanilla stat icons live at `res://items/stats/<stat>.png`, e.g. `max_hp.png`, `hp_regeneration.png`, `lifesteal.png`, `percent_damage.png`, `melee_damage.png`, `ranged_damage.png`, `elemental_damage.png`, `attack_speed.png`, `crit_chance.png`, `engineering.png`, `range.png`, `armor.png`, `dodge.png`, `speed.png`, `luck.png`, `harvesting.png`.

```text
[img=20x20]res://items/stats/max_hp.png[/img]
```

For the scaled version use `Utils.get_scaling_stat_text(stat_name)` (`res://singletons/utils.gd`); the width is computed from `ProgressData.settings.font_size`.

## Text with placeholders

- `{0}`, `{1}`, … in a translation string are filled from `Effect.get_args()`.
- The default `effect.gd` passes one arg: `str(value)`.
- Most custom effects pass two: `value` (0) and `key` (1), with `key` translated via `tr(key.to_upper())`.
- Parse/formatting entry point: `Text.text(key, args, arg_signs)` in `res://singletons/text.gd`.
- Sign and percent rendering: `Text.keys_needing_operator` / `Text.keys_needing_percent` dictionaries keyed by translation key. Add entries by merging at registration.

## Translations

1. Create one CSV per mod with header `key,en,fr,zh,ja,ko,zh_TW,ru,pl,es,pt,de,tr,it` (any subset of columns is fine as long as `key` is first).
2. Drop it into the project. **The Godot editor generates** `<name>.<lang>.translation` files. Ship those, not the CSV — `ModLoaderMod.add_translation()` calls `load()` on a `.translation` resource; there is no runtime CSV import.
3. Register each shipped language in `mod_main.gd`:

```gdscript
for lang in ["en", "fr", "es", "pt", "de", "it"]:
    ModLoaderMod.add_translation("%s/translations/translations.%s.translation" % [dir, lang])
```

4. Wrap strings containing commas in double quotes inside the CSV.
5. Do not modify the vanilla `res://resources/translations/translations.csv`; add your own file.
6. Use `tr("KEY")` to read a translation at runtime.

Reference: vanilla CSV is ~1 MB across 14 languages; the community copy is at <https://github.com/BrotatoMods/Brotato-Translations>.

## Dynamic values in tooltips

Shop descriptions are built when the item first appears, so dynamic values may be stale until purchase; hovering re-runs `get_args()`. Prefer dynamic expressions in `get_args()` over baking numbers into the translation string.
