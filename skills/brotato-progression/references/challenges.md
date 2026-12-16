# Challenges and unlock rewards

`ChallengeData` lives at `res://challenges/global/challenge_data.gd` and extends `ItemParentData`.
Challenges are registered in `ChallengeService` and are also included in an `ItemSetData.challenges`
array so the content set knows about them.

## Fields

| Field | Meaning |
|---|---|
| `my_id` | Challenge id; character-win challenges use `chal_<character-id-suffix>`. |
| `name` | Translation key for the challenge title. Character-win challenges use the character's `CHARACTER_*` key. |
| `description` | Translation key for the description; character-win challenges use `CHAL_CHARACTER_DESC`. |
| `value` | Progress target for stat/tracking challenges; character-win challenges use `1`. |
| `stat` | Effect/stat key for a growth challenge, e.g. `stat_ranged_damage` or `stat_harvesting`. Empty for a win challenge. |
| `additional_args` | Extra translation args for the description. |
| `reward_type` | One of the `RewardType` values below. |
| `reward` | Resource of the matching reward type. Missing/mismatched resources silently fail to unlock. |
| `number` | Optional display number used by some difficulty/stat challenges. |
| `unlocked_by_default` | Leave `false` for an unlock challenge. |
| `icon`, `tier`, `effects`, `tracking_text` | Inherited presentation fields. |

For a character-win challenge, the vanilla shape is:

```text
my_id = "chal_my_character"
name = "CHARACTER_MY_CHARACTER"
description = "CHAL_CHARACTER_DESC"
value = 1
stat = ""
additional_args = [ ]
reward_type = 0                  # ITEM
reward = <the ItemData reward>
unlocked_by_default = false
```

Local adapted example: `references/examples/challenges/chal_example_character.tres`.

## How "win a run with X" is detected

Vanilla 1.2.0.6 scans the win state in `RunData.apply_run_won()`. It does **not** derive the id from
`CharacterData.my_id`; it derives it from the character's display-name key:

```gdscript
var character_chal_name = "chal_" + player_character.name.to_lower().replace("character_", "")
```

For the vanilla Well Rounded character:

- `CharacterData.my_id` is `character_well_rounded`.
- `CharacterData.name` is the translation key `CHARACTER_WELL_ROUNDED`.
- The win challenge id is therefore `chal_well_rounded`.
- `ChallengeService._sync_character_challenge` goes the other way with
  `challenge.my_id.replace("chal_", "character_")`.

Keep all three aligned for a custom character:

```text
CharacterData.my_id = "character_my_hero"
CharacterData.name = "CHARACTER_MY_HERO"
ChallengeData.my_id = "chal_my_hero"
```

If the character name key does not end in the same suffix, the run-win lookup can complete a
different/unknown challenge id. Missing challenges make `ChallengeService.complete_challenge` log
"challenge data not found" and unlock nothing.

On Steam, `apply_run_won()` calls `ChallengeService.complete_challenge(hash, false)` and separately
reports the platform challenge; elsewhere it uses the default platform flag. Test code should pass
`false` so a test does not touch platform achievements.

## Reward types

`ChallengeData.RewardType` is an enum; the numeric values are the values stored in `.tres` files:

| Value | Enum | Reward resource field | `ProgressData` list checked for the unlock |
|---:|---|---|---|
| 0 | `ITEM` | `my_id` | `items_unlocked` |
| 1 | `WEAPON` | `weapon_id` | `weapons_unlocked` |
| 2 | `ZONE` | `my_id` | `zones_unlocked` |
| 3 | `STARTING_WEAPON` | `weapon_id` | `weapons_unlocked` |
| 4 | `CONSUMABLE` | `my_id` | `consumables_unlocked` |
| 5 | `UPGRADE` | `upgrade_id` | `upgrades_unlocked` |
| 6 | `CHARACTER` | `my_id` | `characters_unlocked` |
| 7 | `DIFFICULTY` | handled by the difficulty system | not checked here |
| 8 | `SYSTEM` | `my_id` | `systems_unlocked` |

`ChallengeService.unlock_reward()` finds the reward resource in the corresponding `ItemService`
list by id and pushes `Keys.generate_hash(id)` into the list above. The helper's progress check uses
that same list. `WEAPON` and `STARTING_WEAPON` both unlock weapons; the enum distinction is for the
reward's presentation/use.

Local examples in the reference data include an item reward (`chal_well_rounded`), a weapon reward
(`chal_apprentice`), a character reward (`chal_advanced_technology`), and a system reward
(`chal_banned_items`).

## Registration

Do both of these for a custom challenge:

1. Put the `ChallengeData` resource in your content set:
   `ItemSetData.challenges = [ <ChallengeData>, ... ]`.
2. Make `ChallengeService` know about it. The `ChallengeService` autoload loads update-set
   challenges once in `_ready`; a mod registering content later must add the challenge to the
   service as well. With NewContentLoader, assign the challenge resources to its `challenges` export
   array. In a manual registration, use the same sequence NCL uses:

   ```gdscript
   if not ChallengeService.challenges.has(chal):
       ChallengeService.challenges.append(chal)
   chal.my_id_hash = Keys.generate_hash(chal.my_id)
   ChallengeService.hash_to_id[chal.my_id_hash] = chal.my_id
   ChallengeService.set_stat_challenges()
   ```

   Also include the challenge in the content set's `challenges` array. On unregistration, remove it
   from `ChallengeService.challenges`, `ChallengeService.stat_challenges`, and
   `ChallengeService.hash_to_id` (and from the set) so the id does not linger.

The content-authoring skill covers the shared registration/cache steps; the two calls above are the
challenge-specific part.

## Completing and checking a challenge

`ChallengeService.complete_challenge` takes the **hash**, not the string id:

```gdscript
var chal: ChallengeData = ChallengeService.get_chal(Keys.generate_hash("chal_my_hero"))
if chal != null:
    ChallengeService.complete_challenge(chal.my_id_hash, false)
```

`ChallengeService.is_challenge_completed(hash)` reads `ProgressData.challenges_completed`;
`ChallengeService.sync_challenge_rewards(false)` reconciles rewards for completed challenges at
startup. If a reward is missing from the registered `ItemService` list, the challenge can still be
recorded as complete while its reward never appears.

Use `brotato-test-and-publish`'s `launch_test --mod <ModId> --progress --fresh-profile` to complete
the win challenge, check the reward list, and print the starting inventory. The progress helper
derives `chal_<character suffix>` when no challenge list is supplied. A stale isolated save can
already contain the challenge, so a fresh profile is the reliable way to test a new chain.

## Traps

- The win detection uses `CharacterData.name`, not `my_id`; keep the translation key suffix and the
  challenge id aligned.
- Registering only in `ItemSetData.challenges` is not enough for a late mod registration; add it to
  `ChallengeService` too.
- `complete_challenge` takes a hash. Passing a string does not find the challenge.
- `reward_type` must match the reward resource class and its id field (`weapon_id` vs `my_id`).
- `unlocked_by_default = true` on a character means it is always available; the challenge can still
  exist but is no longer the unlock gate.
- A test that uses a real profile can unlock platform achievements; use the isolated launcher and
  pass `false` when calling `complete_challenge` directly.
- One win → multiple reward challenges requires custom challenge-service behavior; this reference
  documents the vanilla one-challenge/one-reward path only.
