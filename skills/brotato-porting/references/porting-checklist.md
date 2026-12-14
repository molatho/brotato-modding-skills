# Porting checklist

Use this checklist for any port from an older game or ModLoader build. It is deliberately about
migration and acceptance; use `brotato-content-authoring`, `brotato-effects`, and
`brotato-script-extension` for API details.

## 1. Baseline

- [ ] Record the source mod version and the source game / ModLoader versions.
- [ ] Record the target game / ModLoader versions.
- [ ] Snapshot the old mod source. Do not edit the snapshot.
- [ ] Record player-facing counts and behaviors: items, characters, sets, challenges, weapon
  families vs tier resources, hidden helper content.
- [ ] Record any user-reported oddities and whether they reproduce in the snapshot.
- [ ] Keep a diff between the snapshot and the port as you work.

## 2. Inventory

### Dependencies

- [ ] Manifest dependencies, optional dependencies, incompatibilities, and load-before entries.
- [ ] Each dependency's `compatible_game_version` and `compatible_mod_loader_version`.
- [ ] Dependencies bundled inside the old Workshop item or zip.
- [ ] Which bundled dependencies were modified by the old mod author.
- [ ] Which dependencies are obsolete on the current build.
- [ ] The content framework (ContentLoader, NewContentLoader, direct `ItemSetData` / `UpdateData`).

### Content

- [ ] Old content data files and the arrays they populate.
- [ ] Content-set `my_id`, name, icon, and active/unlock behavior.
- [ ] Every weapon tier resource and the `upgrades_into` chain.
- [ ] Per-character starting weapons (`weapons_characters` in ContentLoader).
- [ ] Item IDs, character IDs, set IDs, challenge IDs, and unique `weapon_id` families.
- [ ] Custom effect keys and where they are serialized or initialized.
- [ ] Tiered effect values and chance/threshold progressions.
- [ ] Optional crossover content that refers to other mods.

### Scripts and APIs

- [ ] Every script extension and its parent target path.
- [ ] Every call through a base-game singleton or entity where the signature may have changed.
- [ ] Every base script path or scene path the old mod references.
- [ ] Removed base methods that old animations, units, or effects call.
- [ ] Extension registration that no longer has a target or reason to exist.
- [ ] Runtime-created resources that need hashes or generated IDs.

### Assets and text

- [ ] Icon, sound, texture, font, and scene paths that moved in the current build.
- [ ] `.import` sidecars for assets that remain in the mod.
- [ ] Translation CSV files, `.translation` outputs, and name/effect text keys.
- [ ] Text that mentions old counts or old behavior.

## 3. Dependency and registration migration

- [ ] Extract modified bundled dependencies into separate mods with their own manifests.
- [ ] Drop dependencies the current build no longer needs.
- [ ] Declare current dependencies in the ported mod; never bundle them in the ported zip.
- [ ] Remove the old content-framework dependency and calls if it has been replaced.
- [ ] Create the new content registration (for NCL see `references/content-loader-to-ncl.md`).
- [ ] Include all weapon tiers and update every tier chain.
- [ ] Map per-character starting weapons to the new framework's field.
- [ ] Register custom effect keys in the new framework.
- [ ] Normalize numeric set IDs and update every `set_id` reference.
- [ ] Remove duplicate content IDs.
- [ ] Runtime-gate optional crossover resources; do not hard-reference absent mods.

## 4. Runtime port

- [ ] Every extension parent signature matches the current parent script.
- [ ] Every modified base method has its current name, arity, and parameter types.
- [ ] Effect keys and stat lookups use the current hashed APIs.
- [ ] Custom effect keys exist in the current player and dummy effect dictionaries.
- [ ] Spawn, pooling, and entity-lifecycle calls use the current APIs.
- [ ] Removed movement/behavior scripts have local replacements or are no longer referenced.
- [ ] Animation tracks call current methods or deliberate no-ops.
- [ ] Summon/turret/entity data is set at the correct lifecycle point.
- [ ] Projectile and hitbox source objects satisfy the current effect accessors.
- [ ] Dead extensions are deleted; do not keep no-op wrappers for deleted systems.
- [ ] Assets and translations resolve against the current game.

## 5. Verification

### Static and content

- [ ] Manifest validation passes.
- [ ] Reference validation passes (or every reported issue is a known external drift).
- [ ] The zip builds and contains the expected `mods-unpacked/<id>/` and `.import/` entries.
- [ ] Content smoke exits 0 and its result has `"ok": true`.
- [ ] Expected counts are reported by player-facing category, not by raw registered resource count.

### Gameplay

- [ ] A gameplay playtest runs the custom scenario that exercises the changed code.
- [ ] The playtest result has `"ok": true`.
- [ ] The playtest's `godot.log` and `modloader.log` scan reports no unignored errors.
- [ ] Known engine shutdown-only messages are not mistaken for failures.
- [ ] A second run with a different relevant scenario is run when the mod has multiple runtime paths.

### Content audit

- [ ] No duplicate IDs in items, weapons, characters, sets, or challenges.
- [ ] No numeric IDs that break hash generation.
- [ ] Each tier chain is complete and points forward correctly.
- [ ] Tiered effect values move in a coherent direction (chance, health threshold, range, etc.) or
  the original source and vanilla analog justify the exception.
- [ ] Tooltips read sensibly; no sentinel threshold such as "less than 101% health" unless it is
  deliberately explained and translated.
- [ ] Unique `weapon_id` counts exclude helper-only weapons and are distinguished from tier
  resources.
- [ ] Optional references remain optional.
- [ ] Original-source differences are classified as port regressions or deliberate corrections.

### Packaged

- [ ] The zip is tested in a subscribed Workshop item folder, not only the editor loop.
- [ ] Dependencies are subscribed separately.
- [ ] Both logs are clean after subscribing and starting a fresh run.

## 6. Report template

```markdown
# Port report: <mod> <old version> → <new version>

## Source and target
- Source game / ModLoader:
- Target game / ModLoader:
- Content registration: <old framework> → <new framework>

## Dependencies
- Bundled and unbundled:
- Dropped:
- Added/updated:

## Content registration
- Arrays / content-set ID:
- ID normalizations:
- Tier/link fixes:
- Counts (player-facing vs resources):

## Runtime changes
- Extension signatures:
- API replacements:
- Removed/dead code:
- Asset/translation fixes:

## Verification
- Static / build:
- Content smoke:
- Gameplay playtest scenario and result:
- Content audit:
- Packaged loop:

## Known issues / deliberate decisions
- <original oddity, user decision, or remaining limitation>
```
