---
name: brotato-content-authoring
description: Add new Brotato content — items, weapons (per-tier .tres chains), characters, stats, sets — and register it into ItemService/ZoneService with set-based UpdateData registration, correct hashes, cache invalidation, and shop-pool rebuild. Also covers character body/preview artwork via player.gd and character_panel_ui.gd extensions. Use when adding a weapon, item, character or content pack to Brotato, when content does not appear in the shop, when the character still looks like the base potato, or when authoring a ContentLoader- or NewContentLoader-based content pack. Use brotato-progression for challenges/unlocks, starting-kit choice vs automatic semantics, unique/tier metadata, weapon classes, and stat effectiveness.
---

# Brotato Content Authoring

Add items, weapons, characters and other content to Brotato. Content is `Resource` / `.tres`, never JSON, and it does not appear until it is registered.

## When to use

- "Add a new weapon / item / character".
- Content is authored but never appears in the shop or codex.
- A content pack (many resources at once) is being built.

For the effect side of a resource see `brotato-effects`. For progression semantics (challenges,
starting kits, unique/tier metadata, weapon classes, stat effectiveness) see
`brotato-progression`. For the mod shell see `brotato-mod-skeleton`.

## Prefer an established content framework (encouraged)

Registration is code and easy to get subtly wrong. Unless the mod adds just one trivial resource, or the user explicitly wants zero dependencies, use a dependency that already handles it:

| Framework (mod id) | Source | Needs |
|---|---|---|
| **ContentLoader** — `Darkly77-ContentLoader` | <https://github.com/BrotatoMods/Brotato-ContentLoader> | `Darkly77-Brotils` — <https://github.com/BrotatoMods/Brotato-Brotils> |
| **NewContentLoader** — `Yoko-NewContentLoader` | <https://github.com/CYoJkoY/Yoko-NewContentLoader> | — |

- Pick **one** and use it consistently; do not mix both for the same content.
- Fetch it with the `brotato-workspace` skill's `deps add <git-url>` (it clones to `.deps/` and links the mod folders into `mods-unpacked/`; never vendor it) and declare it in your `manifest.json` `dependencies`.
- Check the framework's `compatible_game_version` in its manifest before adopting it.
- ContentLoader goes further in `references/content-loader.md` (with `references/examples/content_loader/content_loader_usage.gd`); NewContentLoader in `references/registration.md` and `references/examples/content_pack_registration.gd`.

**No-framework registration** (no dependency) is still fine for a single resource when a framework is overkill; that is the minimal set-based recipe in step 4 below.

**Migrating an existing ContentLoader pack?** Use the `brotato-porting` skill for the framework migration and bundled-dependency cleanup; do not layer NewContentLoader on top of old bundled loader copies.

## Workflow

### 1. Choose the content type and copy the vanilla shape

Do not invent a layout — mirror the nearest vanilla resource:

| Content | Reference | Details |
|---|---|---|
| Item | `res://items/all/00_base_game/acid/` | `references/item-schema.md` |
| Weapon | `res://weapons/melee/awl/` | `references/weapon-schema.md` |
| Character | `res://items/characters/apprentice/` | `references/character-schema.md` |

Local `.tres` templates for all three live in `references/examples/templates/`.

Character visuals: `icon` is only the UI icon; the in-run body and the preview's base sprite
are the potato texture plus `item_appearances` overlays. Replacing the body needs extensions of
`player.gd` and `character_panel_ui.gd` (and restoring the preview texture when another character
is selected). Replace and restore the shadow (`Animation/Shadow` / `Character/Shadow`) together
with the body; otherwise it stays the default potato silhouette. The recipe, scaling rule (upscale
the texture, never the animated node scale), and local examples are in
`references/character-visuals.md`.

### 2. Author the `.tres` chain

An item is `ItemData` → `Array[Effect]` (+ optional `ItemAppearanceData`). A weapon is one `WeaponData` + `WeaponStats` + effect `.tres` per tier, linked by `upgrades_into`. A character adds banned lists and effects; its `starting_weapons`/`starting_items` arrays are **choice pools** for the starting screen, not automatic grants. For fixed automatic gear use `starting_item`/`starting_weapon` effects with `storage_method = KEY_VALUE` (see the `brotato-progression` skill).

Minimum item:

```text
my_id = "item_my_thing"
name = "ITEM_MY_THING"            # translation key, not display text
tier = 1                          # 0..6, Tier enum; 0-based
value = 45                        # inside the tier's vanilla price band
icon = <Texture>
effects = [ <effect .tres> ]
tags = [ "stat_max_hp" ]
can_be_looted = true
unlocked_by_default = true        # false hides it until unlocked
```

Effect for a plain stat change — no code:

```text
key = "stat_max_hp"
value = 8
storage_method = 0                # SUM
effect_sign = 3                   # FROM_VALUE
custom_args = [ ]
```

### 3. Add translations

Add a CSV row for every `name` / `text_key` used. Godot generates `.translation` files; ship those and register them with `ModLoaderMod.add_translation`. The CSV → `.translation` workflow and text markup are covered by the `brotato-ui-modding` skill.

### 4. Register the content — required

Content is not visible until it is registered. **If you chose a framework above, follow its API — it performs this step for you.** If you are not using a framework, register an `ItemSetData` wrapped in an `UpdateData` **after the autoloads exist** (deferred from `_ready()`, never `_init()`):

```gdscript
func _ready() -> void:
    call_deferred("_register_content")

func _register_content() -> void:
    var item: ItemData = load("res://mods-unpacked/MyName-CoolThing/content/items/my_thing_data.tres")
    item._generate_hashes()

    var item_set := ItemSetData.new()
    item_set.my_id = "coolthing_content"
    item_set._generate_hashes()
    item_set.items = [item]

    var update := UpdateData.new()
    update.id = "coolthing_content"
    update.name = "My content set"
    update.update_type = UpdateData.UpdateType.UPDATE
    update.item_set = item_set

    ItemService.update_data_list.append(update)
    ItemService.invalidate_items_cache()
    ProgressData.refresh_active_update_data()
    ProgressData.add_unlocked_by_default()
    ItemService.init_unlocked_pool()
```

**Do not append directly to `ItemService.items` / `.weapons` / `.characters`**: in game 1.2.0.6 the
rebuild replaces those arrays from `base_game_item_set` + `update_data_list`, and
`ItemService.add_mod_item()` only writes a private list the rebuild never reads. Weapons also need
every tier in `item_set.weapons` plus `upgrades_into`/`previous_upgrade` links; characters go in
`item_set.characters`; invalidate the matching caches. The full primary recipe, NCL checklist and
traps are in `references/registration.md`; the complete example is
`references/examples/set_based_registration_mod_main.gd`.

### 5. Verify

- DebugService → `Add All Items` / `Add All Weapons`, or `Debug Items` / `Debug Weapons` → the content is there.
- Fresh run starts clean; shop shows the content.
- `modloader.log` has no errors.
- For runtime-only content behavior (summons, clones, item triggers, custom effects), run `brotato-test-and-publish`'s `launch_test --playtest`; the content smoke only proves registration/unlock state.

## Invariants

- Content goes through an `UpdateData`/`ItemSetData`; direct appends to `ItemService.items` / `.weapons` / `.characters` are erased by the rebuild.
- After registering or mutating: invalidate the caches, `ProgressData.refresh_active_update_data()`, `ProgressData.add_unlocked_by_default()`, then `ItemService.init_unlocked_pool()`.
- **Never register in `_init()`** — ModLoader runs before `ItemService`/`ProgressData`; use `call_deferred` from `_ready()`.
- Runtime-created resources need hashes (`_generate_hashes()` or `my_id_hash` / `weapon_id_hash`).
- `tier` is 0-based; `cooldown` is in **ticks at 60/sec**.
- An effect `key` with no reader is a silent no-op.
- Vanilla files cannot be overwritten; add new resources under your mod folder.

## Pitfalls quick list

- Registering in `_init()` or appending directly to `ItemService.items` → autoloads missing or the append is overwritten by the rebuild.
- Forgetting `refresh_active_update_data()` / `add_unlocked_by_default()` / `init_unlocked_pool()` → content invisible.
- Forgetting `invalidate_*_cache()` → content stays invisible even after registration.
- Forgetting `_generate_hashes()` → id lookups return null.
- `unlocked_by_default = false` → content hidden until unlocked.
- Weapon cost/cooldown out of scale → looks broken in the shop.
- Missing translation rows → raw keys shown.

## References

- `references/content-loader.md` — using ContentLoader (`Darkly77-ContentLoader` + `Darkly77-Brotils`).
- `references/examples/README.md` — local content-pack scripts and `.tres` templates.
- `references/item-schema.md` — `ItemParentData`/`ItemData` fields, tags, price bands, Acid example.
- `references/weapon-schema.md` — layout, `WeaponData`, full `WeaponStats`, cooldown ticks, costs.
- `references/character-schema.md` — character fields, balance extremes, `unlocked_by_default` trap.
- `references/character-visuals.md` — icon vs body, player/preview extensions, scaling recipe.
- `references/registration.md` — set-based registration recipe for 1.2.0.6 (`ItemSetData` + `UpdateData`), timing, traps, and the full NCL checklist.
