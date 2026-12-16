---
name: brotato-progression
description: Author Brotato progression and unlock content — ChallengeData win/stat challenges and reward types, character-win detection and the chal_<character_id> naming convention, unlock/reward chains, starting kits (automatic starting_item/starting_weapon effects versus starting_items/starting_weapons choices), unique-item and tier/price/stat conventions, base-game weapon classes via WeaponData.sets, and stat-gain effectiveness (StatGainsModificationEffect / gain_stat_*). Use when adding challenges, unlock rewards, unlock chains, starting loadouts, unique items, weapon classes, or "+X% damage effectiveness" effects, and when designing the progress test that must prove them.
---

# Brotato Progression

This skill covers progression semantics and the metadata that unlocks content. Registration mechanics for
items, weapons, characters, scripts, and update sets live in the `brotato-content-authoring` skill;
custom `Effect` subclasses live in `brotato-effects`. This skill is the home for challenges, unlock
detection, starting-kit behavior, and the less-obvious stat/item conventions.

## The decision that causes the most bugs: starting gear

`CharacterData.starting_items` and `starting_weapons` populate the **starting-choice** screen. They are
not automatic grants, and only unlocked entries appear there.

For gear every run must grant without a choice, attach an `Effect` to the character with:

```text
key = "<item_id or weapon_id>"
custom_key = "starting_item"       # or "starting_weapon"
storage_method = 1                 # KEY_VALUE
value = 1                          # count; raise for multiple copies
```

`RunData.add_starting_items_and_weapons()` consumes those effects after the choice screen. Full
details, including why `starting_items` is a choice pool: `references/starting-kits.md`.

## Authoring a challenge

1. Create a `ChallengeData` resource with `my_id`, `name`/`description` translation keys, `value`,
   `reward_type`, and `reward`.
2. Register it in an `ItemSetData.challenges` array in the content set that is activated by your
   `UpdateData`.
3. For a per-character win, make the character and challenge IDs align: the game builds the challenge
   name from the character's `name` key. Use the `chal_<character_id>` convention described in
   `references/challenges.md`.
4. Verify with the `brotato-test-and-publish` skill's `launch_test --progress --mod <ModId>
   --fresh-profile`. The progress helper completes the configured challenges, checks reward unlocks,
   and reports the starting inventory. A stale isolated save can make a chain check pass without
   completing anything, so use `--fresh-profile` for a deterministic run.

Challenge field and reward-type tables, reward lists, and the exact win-detection code:
`references/challenges.md`.

## Item and weapon conventions

- Unique items use `max_nb = 1`; `-1` is unlimited and `0` keeps an item out of the unlocked offer
  pool.
- Player-facing Tier II/III/IV are engine tier 1/2/3; tier 0 is the unnumbered Tier I.
- The engine stat shown as "Damage" is `stat_percent_damage`; `stat_damage` is a display/text key.
- Match the tier's price band and use engine stat keys in `tags`.
- Weapon classes are `ItemSetData` resources assigned through `WeaponData.sets`; `scaling_stats` takes
  `[stat_id, weight]` pairs and can use non-damage stats such as dodge or crit chance.

Short tables and base-game class paths: `references/item-metadata.md` and
`references/weapon-classes.md`.

## Stat effectiveness is a different mechanism

A flat `+X` stat is an ordinary `Effect` with `key = "stat_<stat>"`. A `+25%` **effectiveness** modifier
is a pseudo-stat: `StatGainsModificationEffect` adds to the `gain_<stat>` effect key, and
`RunData.get_stat` multiplies the stat by `get_stat_gain`. Do not model effectiveness as flat points.
The mechanism, a ready-to-copy effect, and the stats it can modify:
`references/stat-effectiveness.md`.

## References

- `references/challenges.md` — ChallengeData fields, character-win naming/detection, reward types,
  registration, and test hashes.
- `references/starting-kits.md` — starting choices versus automatic effects, Effect keys/storage,
  `RunData.add_starting_items_and_weapons`, and inventory verification.
- `references/item-metadata.md` — unique items, tier labels, price bands, and stat-ID mapping.
- `references/weapon-classes.md` — base weapon classes, `WeaponData.sets`, and `scaling_stats`.
- `references/stat-effectiveness.md` — `StatGainsModificationEffect`, `gain_stat_*`, and the
  `get_stat_gain` calculation.
- `references/examples/README.md` — local adapted examples (challenge, starting effects, effectiveness,
  scaling stats).
