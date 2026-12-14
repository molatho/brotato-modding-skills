# ContentLoader → NewContentLoader (NCL 1.5.0)

`Darkly77-ContentLoader` packs ship `ContentData` resources and call
`content_loader.load_data(...)`. `Yoko-NewContentLoader` instead discovers a `NewContentData.tres`
at the mod root and registers a content set through the current `ItemSetData` / `UpdateData`
path. Do not adapt the old loader in place for a current-build port; migrate the data.

## NCL content data facts (verified against NCL 1.5.0)

- The file is at `res://mods-unpacked/<mod-id>/NewContentData.tres` and points at the NCL base
  script:

  ```text
  [gd_resource type="Resource" load_steps=... format=2]
  [ext_resource path="res://mods-unpacked/Yoko-NewContentLoader/NewContent.gd" type="Script" id=1]

  [resource]
  script = ExtResource( 1 )
  content_name = "My Mod"
  my_id = "MyName-MyMod"
  characters = [ ... ]
  items = [ ... ]
  weapons = [ ... ]
  sets = [ ... ]
  challenges = [ ... ]
  extra_starting_weapons = { "character_id": [ "weapon_id_1", ... ] }
  effect_keys_full_serialization = [ "my_custom_effect" ]
  ```

- `my_id` is the content-set/update ID. Use the mod's manifest id so the set can be identified
  consistently. `content_name` is the player-facing content-set name.
- NCL's current exports include `content_name`, `content_icon`, `content_logo`, `my_id`,
  `groups_in_all_zones`, `music_tracks`, `backgrounds`, `characters` (not `chars`), `entities`,
  `elites`, `bosses`, `stats`, `items`, `meca_items`, `mutant_items`, `evolution_items`, `weapons`,
  `extra_starting_weapons`, `effects`, `consumables`, `upgrades`, `sets`, `difficulties`, `icons`,
  `title_screen_backgrounds`, `translations`, `challenges`, `zones`, `tracked_items`,
  `tracked_effects`, `primary_stats_list`, `effect_keys_full_serialization`,
  `effect_keys_with_weapon_stats`, `translation_keys_needing_operator`,
  `translation_keys_needing_percent`, and the effect-behaviour arrays. Some older notes still say
  `chars` or a differently named content file; verify the export list against the installed
  `NewContent.gd` before authoring.
- NCL registers `ItemSetData` plus an `UpdateData` and handles cache invalidation, translations,
  shop-pool filtering, and removal for you. Do not append directly to `ItemService.items` /
  `.weapons` / `.characters`.
- NCL is a dependency, not content to bundle. Declare `Yoko-NewContentLoader` in the manifest and
  subscribe to it for packaged tests.

## Mapping the old ContentLoader data

| ContentLoader `ContentData` | NCL `NewContentData.tres` | Notes |
|---|---|---|
| `characters` | `characters` | Character resources. Verify the current schema. |
| `items` | `items` | Item resources. |
| `weapons` | `weapons` | **All tier resources**, linked by `upgrades_into` / `previous_upgrade`. |
| `sets` | `sets` | Set resources. |
| `challenges` | `challenges` | Must have unique IDs. |
| `upgrades` | `upgrades` | If still used by the current game. |
| `consumables` | `consumables` | If still used. |
| `elites` | `elites` | If still used. |
| `difficulties` | `difficulties` | If still used. |
| `weapons_characters` | `extra_starting_weapons` | Convert from resource arrays to a dictionary: character `my_id` → array of weapon `my_id` strings. |
| custom effect keys | `effect_keys_full_serialization` | Keeps custom keys in serialized player effect data. Add `effect_keys_with_weapon_stats` when the current game needs it. |
| `debug_items`, `debug_weapons` | Fold into normal arrays | NCL 1.5.0 has no debug arrays; keep debug content flagged as appropriate or leave it out of release. |
| — (new fields) | `content_name`, `my_id` | NCL content-set display name and content-set id. Use the manifest id for `my_id`. |

### Starting weapons

The old `weapons_characters` field is an array of per-character weapon resource arrays. NCL's
`extra_starting_weapons` is a **dictionary** keyed by character ID, with each value an array of
weapon IDs. For example:

```text
extra_starting_weapons = {
  "character_well_rounded": [ "weapon_usp_1", "weapon_my_mod_gun_1" ],
  "character_hunter": [ "weapon_usp_1", "weapon_bow_1" ]
}
```

Pair each old per-character list with the correct character `my_id` (inspect the old content array
order and any base-game entries), and convert each weapon resource to its `my_id` (the tier
instance), not its family `weapon_id`. `weapons_characters` entries may include base-game characters,
not only the old mod's characters.

## Migration steps

1. **Inventory the old content.** Keep the old `content_data` resources as source evidence. List
   every array and every resource count.
2. **Add NCL and remove the old registration.** Add `Yoko-NewContentLoader` to the manifest; remove
   the ContentLoader dependency and its `load_data` calls once the old data is migrated.
3. **Create `NewContentData.tres`** at the mod root with the NCL base script and the mapped arrays.
4. **Include every tier.** Register all `WeaponData` tier resources, not only the base tier. Keep
   `upgrades_into` and `previous_upgrade` links intact.
5. **Convert starting weapons** to `extra_starting_weapons` as above.
6. **Register custom effect keys** with `effect_keys_full_serialization`; otherwise custom
   serialized effects may be missing from player effect dictionaries.
7. **Normalize content IDs**:
   - descriptive string set IDs, never numeric-only IDs; update every `set_id` reference;
   - unique challenge and item IDs across all files;
   - duplicate `my_id` values can make content unreachable or overwrite each other.
8. **Handle optional interop.** Do not put `res://mods-unpacked/<OtherMod>/...` references in
   resources for optional mods. Resolve optional content at runtime, or omit it when the other mod
   is absent.
9. **Verify against the installed NCL.** Run validation, the content smoke, and a gameplay playtest.
   A content report that lists resources is not proof of a live run.

## Count semantics

NCL's content report counts registered resources, not player-facing families:

- `weapons` counts **tier resources**. A 44-weapon mod with four tiers can report ~150 weapon
  entries.
- Count unique `weapon_id` values for player-facing weapon families.
- Internal helper weapons can be registered but hidden from normal acquisition; they still count as
  a distinct `weapon_id`. Keep them in the registration if a clone/summon uses them, but exclude
  them from the advertised weapon count.
- Verify the expected player-facing counts against the old mod's description or documentation, then
  explain the resource counts separately.

Extatonion 1.5.0 is a useful example: 66 items, 10 characters, 7 sets, 22 challenges, 150 weapon
tier resources, 44 player-facing weapons, and one hidden shadow-copy helper weapon.

## Common failures

- **`chars` is not the field name.** NCL 1.5.0 exports `characters`; an empty `chars` array leaves
  characters unregistered.
- **A missing tier.** No error until the tier is expected in the shop, upgrade chain, or starting
  kit.
- **Missing custom effect keys.** The effect looks present in the editor but custom state is not
  serialized or is absent from `RunData` effect dictionaries.
- **Old ContentLoader still bundled.** The old loader's duplicate registration races with NCL; remove
  its dependency and calls.
- **Numeric set IDs.** `Keys.generate_hash` asserts for some numeric IDs; use descriptive strings.
- **Duplicate challenge IDs.** A D0 and D5 challenge sharing the same `my_id` can survive a content
  smoke and fail at the challenge layer.
