# Observed version deltas: 1.1.9.3 → 1.2.0.6

These changes were observed while porting a large ContentLoader-based content mod from 1.1.9.3 /
an older ModLoader to 1.2.0.6 / ModLoader 6.3.0 / NCL 1.5.0. Treat this as a starting list, not an
authoritative API reference: read the current parent script and grep the recovered project for the
exact signature before changing code.

## Content registration and IDs

| Issue | Symptom | Port fix |
|---|---|---|
| Old ContentLoader is not compatible with the current build | load errors, `elites` lookup failures, hash assertions | migrate to NCL (or direct `ItemSetData` / `UpdateData`); remove the old loader dependency |
| Numeric set IDs (for example `101`) | `Keys.generate_hash` assertion on non-string-safe IDs | rename to descriptive string IDs and update every `set_id` reference |
| Duplicate challenge IDs (D0 and D5 files) | duplicate challenge registrations or wrong challenge data | give each challenge a unique `my_id` |
| Custom effect keys missing from serialization | custom state is dropped or absent from player effect dictionaries | register the keys in NCL's `effect_keys_full_serialization` (and initialize them in the player/dummy effect dictionaries) |
| Old content data has `weapons_characters` | characters lose their extra starting weapons | map to NCL `extra_starting_weapons` as a dictionary of character ID → weapon ID array |
| Old content data omits later tiers | tiers missing from shops/upgrades | include every tier resource and preserve `upgrades_into` / `previous_upgrade` |
| Hard references to optional crossover resources | validation/load fails when the optional mod is absent | resolve at runtime or gate the content; do not hard-reference another mod's resources |

## Effects, lookups, and RunData

| Issue | Symptom | Port fix |
|---|---|---|
| Old string effect keys | effects look present but do nothing | use current hashed keys (`Keys.*` / `Keys.generate_hash`) and current stat keys |
| `ItemService.get_element` with string IDs | no lookup or type error | use `ItemService.get_element_safe` where the current API expects a string id |
| Direct appends to `ItemService.*` | content disappears after the 1.2.0.6 rebuild | use `ItemSetData` in an `UpdateData` (or NCL) and invalidate/refresh/unlock/rebuild |
| Old `PlayerRunData` extension | extension apply failure such as `Can't call non-static function 'duplicate' in script` | move the hook to the owning singleton (for example a `RunData` extension) or another supported seam |
| Custom keys missing from dummy/player dictionaries | tooltip/scaling or serialization reads fail | initialize custom keys in `RunData.dummy_player_effects` and each player's effect data |

## Extension and API signatures

| Issue | Symptom | Port fix |
|---|---|---|
| Parent method arity/type changed | parse error when the extension loads | update the signature to the current parent (`add_item(item, player_index, is_selection: bool = false)`, `clean_up_room()` with no arguments, etc.) |
| Dead extension target | extension load failure or no-op | delete the extension if its system no longer exists; do not leave stale wrappers |
| Old spawn signatures | parse/runtime errors at spawn time | use `SpawnRequest`, `EntityBirth.start(request)`, and the current `EntitySpawner.spawn_entity(...)` / `spawn_entity_birth(...)` shapes |
| Old entity pooling assumptions | freed custom entities stay dead or return to the wrong pool | understand the current pool; mark no-pool custom entities and queue-free them through an `Entity` extension |
| Old animation method tracks | `Invalid method call` at animation playback | replace removed methods such as `set_to_be_destroyed` with the current method (`stop` in the projectile animations observed) |
| Missing helper methods on custom units | `Invalid method call 'play_step_sound'`, missing burning-spread hooks | add deliberate no-ops where the animation/behavior calls them, or port the current behavior |
| Summon/turret data set before the node is ready | `get_animation` on `Nil`, null hitboxes | set data after adding/initializing the node; satisfy current effect accessors with a valid hitbox/proxy |
| Removed base movement behavior | missing script path | create a local follow behavior or use the current movement API |

## Assets and package content

| Issue | Symptom | Port fix |
|---|---|---|
| Sound paths moved into base-game folders | missing sound resources | update paths and keep `.import` caches for any mod-local assets |
| Missing icons/paths after a content change | empty icon or load error | re-home or supply the asset; run reference validation |
| Old `.import` sidecars left stale | missing textures when packaged | rebuild the import cache and include the referenced `.import` files in the zip |
| Dependencies copied into the old Workshop item | duplicate or stale loaders race with current frameworks | unbundle modified dependencies into separate mods, update manifests, and never bundle dependencies in the ported zip |

## Content audit beyond the port

These are not API changes, but they are common ways a port passes load checks and still looks wrong:

- **Tier progression.** Compare chance and health thresholds across tiers with the original source
  and the vanilla analog. A sequence that rises then falls (for example 100/100/100/80) deserves a
  deliberate decision; the vanilla Flute uses a rising 60/65/70/75 charm-threshold sequence.
- **Sentinel values.** A value like `101` used as "always" can render as "less than 101% health".
  Decide whether to preserve the sentinel and adjust the tooltip/behavior, or normalize the value
  with the user's approval; do not silently change balance.
- **Counts.** NCL's weapon count is tier resources. Report unique `weapon_id` families and call out
  registered helper-only weapons separately. Do not let a resource count stand in for a player-facing
  count.
- **Original bugs vs regressions.** Diff the old source first. A property present in the old data is
  not a port regression; label it and ask before changing it. A port fix should be traceable to a
  migration requirement or a user-approved correction.

## How to verify a suspected delta

1. Grep the current recovered project for the base method or resource path; compare the signature
   with the parent script.
2. Check `godot.log` and `modloader.log` for parse/extension/runtime lines.
3. Run the content smoke, then the gameplay playtest with the runtime scenario the changed code
   affects (the `--playtest` mode of `brotato-test-and-publish`).
4. For a data value, compare the snapshot and the vanilla analog before editing.
