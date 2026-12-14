# Content registration — set-based (game 1.2.0.6)

Content does not self-register by existing. In game 1.2.0.6, `ItemService._rebuild_items()`,
`_rebuild_weapons()` and `_rebuild_characters()` clear their caches and rebuild **from
`base_game_item_set` plus every `UpdateData.item_set` in `ItemService.update_data_list`**.
Direct appends to `ItemService.items` / `.weapons` / `.characters` are therefore overwritten on the
next rebuild. `ItemService.add_mod_item()` only fills the private `_mod_items` list, which the
rebuild path never reads — do not rely on it.

For non-trivial content prefer a framework that handles this (ContentLoader:
`references/content-loader.md`; NewContentLoader: Way 2 below). The primary recipe here is the
no-framework version: register an `ItemSetData` wrapped in an `UpdateData`.

## Timing — register after the autoloads exist

ModLoader is an early autoload; its mod `mod_main` nodes are created during ModLoader's init, before
`ItemService` and `ProgressData` exist. **Never register content from `_init()`.** Load in `_ready()`
and defer:

```gdscript
func _ready() -> void:
    call_deferred("_register_content")
```

`call_deferred` runs after the autoloads have been created and their `_ready()` calls have run;
`yield(get_tree(), "idle_frame")` is an equivalent postponement.

## Primary recipe — set-based registration (no dependency)

The local script equivalent is `references/examples/set_based_registration_mod_main.gd`.

```gdscript
extends Node

const MOD_ID := "MyName-CoolThing"
const CONTENT_SET_ID := "coolthing_content"
const LOG_NAME := "CoolThing:Content"


func _ready() -> void:
    call_deferred("_register_content")


func _register_content() -> void:
    # Avoid registering twice (e.g. after a scene reload).
    for existing in ItemService.update_data_list:
        if existing != null and existing.id == CONTENT_SET_ID:
            return

    var base := ModLoaderMod.get_unpacked_dir().plus_file(MOD_ID).plus_file("content")
    var item: ItemData = load(base.plus_file("items/my_thing_data.tres"))
    var weapon_t1: WeaponData = load(base.plus_file("weapons/my_weapon/1/my_weapon_data.tres"))
    var weapon_t2: WeaponData = load(base.plus_file("weapons/my_weapon/2/my_weapon_data.tres"))

    item._generate_hashes()
    weapon_t1._generate_hashes()
    weapon_t2._generate_hashes()
    weapon_t1.upgrades_into = weapon_t2       # link the tier chain yourself;
    weapon_t2.previous_upgrade = weapon_t1    # ItemService only links base content in _ready()

    var item_set := ItemSetData.new()
    item_set.my_id = CONTENT_SET_ID
    item_set._generate_hashes()
    item_set.items = [item]
    item_set.weapons = [weapon_t1, weapon_t2]
    # item_set.characters = [character]        # CharacterData, hashed the same way

    var update := UpdateData.new()
    update.id = CONTENT_SET_ID
    update.name = "My content set"
    update.update_type = UpdateData.UpdateType.UPDATE
    update.item_set = item_set
    # Optional display fields used by the content-set selector:
    # update.icon = ...
    # update.baner_logo = ...
    # update.color = Color.white

    for stat in ItemService.stats:
        stat.generate_hashes()
    Utils.reset_stat_keys()

    ItemService.update_data_list.append(update)
    ItemService.invalidate_items_cache()
    ItemService.invalidate_weapons_cache()
    ItemService.invalidate_characters_cache()
    ProgressData.refresh_active_update_data()
    ProgressData.add_unlocked_by_default()
    ItemService.init_unlocked_pool()

    ModLoaderLog.info("Registered content set " + CONTENT_SET_ID, LOG_NAME)
```

What each piece does:

- **`ItemSetData.items` / `.weapons` / `.characters`** are what the rebuild reads. Put your
  resources there (all weapon tiers, not just the first). `.stats` and `.challenges` also exist on
  the item set, but custom stats/upgrades/consumables/sets/difficulties/effects still need the
  normal `ItemService.*` / framework registration described in Way 2.
- **`UpdateData`** makes the set known to the content-set system. `update_type =
  UpdateData.UpdateType.UPDATE`; `update.id` must be unique; every available update in
  `ItemService.update_data_list` also appears in the game's Item Sets selector, so this is what makes
  a mod pack selectable/toggleable.
- **`ProgressData.refresh_active_update_data()`** rebuilds `active_update_data` from
  `ItemService.update_data_list`; without it `init_unlocked_pool()` does not see the new set.
- **`ProgressData.add_unlocked_by_default()`** generates hashes and adds the resources whose
  `unlocked_by_default` is `true` to `ProgressData.items_unlocked` / `weapons_unlocked` /
  `characters_unlocked`.
- **`ItemService.init_unlocked_pool()`** rebuilds the loot pools from the active item sets. After
  any later resource mutation, re-run the invalidation → refresh → add-unlocked → init sequence.
- If you register after the game has already started (not the normal case), the four calls at the
  end are still what makes the content visible and lootable.

## Way 2 — NewContentLoader (recommended for non-trivial packs)

Depend on `Yoko-NewContentLoader` (mod id `Yoko-NewContentLoader`) and ship a `NewContent.gd`
subclass + a `NewContent.tres`:

```gdscript
# MGEPNewContent.gd
extends "res://mods-unpacked/Yoko-NewContentLoader/NewContent.gd"
```

`MoreGhostExpansionPack` is the worked example; the local equivalent is
`references/examples/more_ghost_expansion/NewContent.gd` with `NewContentData.tres`. A simplified
`add_resources()` / `remove_resources()` sequence is in
`references/examples/content_pack_registration.gd`.

NCL uses the same set-based path internally (`_ncl_register_item_set()` creates the `ItemSetData` and
`UpdateData` and appends to `ItemService.update_data_list`) and gives you, for free:

- content set / `UpdateData` registration so the pack appears in the Item Sets selector
- hashing, translations, `remove_resources()` for clean disable
- tracked-item/effect registration
- filtering of disabled content out of every shop pool

It exposes one export array per content category: `chars`, `entities`, `elites`, `bosses`, `stats`,
`items`, `weapons`, `effects`, `consumables`, `upgrades`, `sets`, `difficulties`, `icons`,
`backgrounds`, `title_screen_backgrounds`, `challenges`, `zones`, plus `extra_starting_weapons`,
`tracked_items`, `tracked_effects`, `translation_keys_needing_operator`,
`translation_keys_needing_percent`, and effect-behaviour arrays.

## What NCL does — and what a manual implementation must cover

From `NewContent.gd::add_resources()` / `remove_resources()` (local equivalents:
`references/examples/content_pack_registration.gd`,
`references/examples/more_ghost_expansion/NewContent.gd`):

| Step | Call |
|---|---|
| register in the pack registry | `ProgressData.ncl_registered_contents.append(self)` |
| hashes | `_generate_hashes()` on every resource that has it |
| translations | `TranslationServer.add_translation(t)` per `Translation` |
| zones / entities / bosses | append to `ZoneService.zones`, `ItemService.entities`, `ZoneService.bosses` |
| stats / consumables / upgrades / sets / difficulties / icons / backgrounds / effects | append to the matching `ItemService.*` array |
| recompute stat keys | `Utils.reset_stat_keys()` |
| effect behaviours | append to `EffectBehaviorService.{scene,enemy,player}_effect_behaviors` |
| text sign/percent metadata | `Text.keys_needing_operator` / `.merge(...)` |
| tracked items / effects | `RunData.init_tracked_items` / `ncl_init_tracked_effects` |
| challenges | `ChallengeService.challenges` + `hash_to_id` + `set_stat_challenges()` |
| pack as a selectable content set | build `ItemSetData` + `UpdateData(UpdateType.UPDATE)`, append to `ItemService.update_data_list` |
| invalidate | `ItemService.invalidate_{items,weapons,characters}_cache()` |
| refresh active sets | `ProgressData.refresh_active_update_data()` |
| unlock defaults | `ProgressData.add_unlocked_by_default()` |
| rebuild shop pools | `ItemService.init_unlocked_pool()` |

## Traps (each one causes a silent failure)

- **Appending directly to `ItemService.items` / `.weapons` / `.characters`** ⇒ the rebuild replaces
  those arrays from `base_game_item_set` + `update_data_list`; the content disappears. Use an
  `UpdateData`/`ItemSetData`.
- **`ItemService.add_mod_item(item)`** ⇒ only appends to `_mod_items`, which `_rebuild_*` never
  reads. Do not use it as the registration mechanism.
- **Registering in `_init()`** ⇒ `ItemService` and `ProgressData` are not ready yet; defer from
  `_ready()`.
- **Forgetting `refresh_active_update_data()`** ⇒ the new set is not active, so
  `init_unlocked_pool()` skips it.
- **Forgetting `add_unlocked_by_default()`** ⇒ `unlocked_by_default` content never gets added to
  `ProgressData.*_unlocked`, so it never enters the pool.
- **Forgetting `invalidate_*_cache()`** ⇒ lazy caches still return the old lists.
- **Forgetting `init_unlocked_pool()`** ⇒ content is known but not lootable.
- **Forgetting `_generate_hashes()` on resources / the item set** (or runtime-created resources) ⇒
  lookups miss: `.tres` files store ids, hashes are computed at registration.
- **Forgetting weapon tier links** ⇒ `upgrades_into` / `previous_upgrade` are unresolved. Link them
  manually; `ItemService._ready()` only links the base content.
- **`unlocked_by_default = false`** ⇒ content stays invisible until unlocked; set it `true` while
  developing.

## Verification

- The content-set selector (Item Sets page) lists `update.name`; select it.
- DebugService → `Add All Items` / `Add All Weapons`, or `Debug Items` / `Debug Weapons`.
- In a fresh run, the content appears in the shop; without DebugService, use
  `ProgressData.add_unlocked_by_default()` (above) with `unlocked_by_default = true`.
- In code: `ItemService.get_item_from_id(item.my_id_hash)` /
  `ItemService.get_base_weapon(weapon.weapon_id_hash)` return your resources;
  `ProgressData.active_update_data.has(CONTENT_SET_ID)` is `true`.
