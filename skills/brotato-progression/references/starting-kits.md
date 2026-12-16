# Starting kits: automatic gear versus starting choices

This is the most common progression trap in Brotato modding. `CharacterData.starting_items` and
`CharacterData.starting_weapons` are **choice pools** for the starting-equipment screen. They do not
grant gear automatically. Gear that every run must receive comes from character `Effect` resources
with the `starting_item` / `starting_weapon` custom keys, consumed by
`RunData.add_starting_items_and_weapons()`.

## Two different mechanisms

| What you want | Where to author it | What the player sees |
|---|---|---|
| Always grant item(s)/weapon(s), no choice | Character `effects` array with `custom_key = "starting_item"` or `"starting_weapon"`, `storage_method = KEY_VALUE` | Gear is already in the run after the starting screen |
| Offer a choice of starting weapons/items | `CharacterData.starting_weapons` / `CharacterData.starting_items` arrays of resources | The starting-choice screen lists the unlocked entries; the player picks |
| Banish/lock the starting choice screen | `starting_weapons = []` and `starting_items = []` | The game falls through to the next screen |

`weapon_selection.gd::_get_unlocked_elements` filters `starting_weapons` and `starting_items` by
`ProgressData.weapons_unlocked` / `ProgressData.items_unlocked`. If an item or weapon is still locked,
it is not offered as a starting choice. A character with no weapon slots and no starting items goes
straight to difficulty selection, where `RunData.add_starting_items_and_weapons()` still runs.

## Automatic gear: the Effect shape

Use the base `Effect` script (`res://items/global/effect.gd`). The `key` is the **item id or weapon
id**, and the `custom_key` selects the bucket read by the run-start code:

```text
script = ExtResource( 1 )          # res://items/global/effect.gd
key = "item_garden"                # item id for starting_item; weapon id for starting_weapon
text_key = "effect_starting_item"
value = 1                          # number of copies granted
custom_key = "starting_item"       # or "starting_weapon"
storage_method = 1                 # Effect.StorageMethod.KEY_VALUE
effect_sign = 3                    # FROM_VALUE (tooltip sign)
custom_args = [ ]
```

Why `KEY_VALUE` matters: `Effect.apply()` stores `[key_hash, value]` in the `custom_key` bucket.
`RunData.add_starting_items_and_weapons()` expects those pairs and loops `value` times:

```gdscript
var effects = get_player_effects(player_index)
if effects[Keys.starting_item_hash].size() > 0:
    for item_id in effects[Keys.starting_item_hash]:
        for i in item_id[1]:
            var item = ItemService.get_element(ItemService.items, item_id[0])
            add_item(item, player_index)
```

`SUM`/`APPEND_*` do not create the pair shape the run-start code needs. Use `KEY_VALUE` for both
starting items and starting weapons. The same shape exists for `cursed_starting_item` and
`cursed_starting_weapon` (only applied when `ProgressData.is_curse_active()`).

Local examples:

- `references/examples/starting/starting_item_effect.tres` (adapted from Farmer's Garden effect)
- `references/examples/starting/starting_weapon_effect.tres` (adapted from Archaeologist's Whip)

Attach the effect to the character's `effects` array. An effect on an item that is equipped before
`add_starting_items_and_weapons()` would also work, but a character effect is the straightforward
start-of-run source. The character's `effects` array is where the vanilla Farmer's Garden grant lives.

## Starting choices: the arrays

`CharacterData.starting_items` and `starting_weapons` hold resource references, for example:

```text
starting_weapons = [ <wrench_data.tres>, <knife_data.tres>, ... ]   # choice pool
starting_items = [ <item_my_starting_choice.tres> ]                 # choice pool
```

Those are offered by the starting-selection screen. Only unlocked entries are shown. Do not put the
same gear in both a choice array and an automatic effect unless you deliberately want a duplicate in
the starting UI and an extra grant after selection.

If you want a **fixed starting loadout** with no choice, leave both arrays empty and use automatic
effects. If you want a **player choice**, leave the automatic effect out and add the resource pool to
the arrays.

## Verifying the starting loadout

The `brotato-test-and-publish` skill's playtest helper now reports the inventory after the automatic
kit is applied, before its additional test items are added. Its `progress` mode is stricter:

- it adds the character, applies only the automatic starting effects, and prints item/weapon counts;
- it compares against `.brotato-playtest.json`'s optional `expected_starting_items` and
  `expected_starting_weapons` arrays when present;
- it completes configured challenges and checks their reward unlocks;
- it fails a fresh-chain check if a challenge was already complete.

Example recipe fields for an automatic four-item kit:

```json
{
  "character": "character_my_character",
  "challenges": ["chal_my_character"],
  "expected_starting_items": ["item_start_a", "item_start_a", "item_start_a", "item_start_b"],
  "expected_starting_weapons": []
}
```

Run the progress check with a fresh isolated profile:

```bash
python  scripts/launch_test.py <workspace> --mod <ModId> --progress --fresh-profile --no-window
powershell -ExecutionPolicy Bypass -File scripts/launch_test.ps1 <workspace> -Mod <ModId> -Progress -FreshProfile -NoWindow
bash    scripts/launch_test.sh <workspace> --mod <ModId> --progress --fresh-profile --no-window
```

The launcher and helper paths belong to the `brotato-test-and-publish` skill. The progress helper
reports the actual inventory even when a challenge fails.

## Traps

- `starting_items = [...]` does not grant those items automatically; it fills the choice screen.
- `starting_weapons` is not auto-selected in a fresh run; the selection screen picks/asks. If a
  playtest helper adds all of them, that is a test shortcut, not the real run behavior.
- A locked item/weapon is filtered out of the choice list. Set `unlocked_by_default` or unlock it via
  a challenge while testing.
- Automatic gear uses `KEY_VALUE` and an effect `key` equal to the resource id, not a display name.
- `storage_method = APPEND_KEY` or `SUM` produces a value shape the run-start loop does not read.
- The starting grant runs after character selection; a custom script that jumps straight into a run
  must call `RunData.add_starting_items_and_weapons()` itself or use the vanilla start flow.
