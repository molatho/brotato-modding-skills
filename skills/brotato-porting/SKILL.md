---
name: brotato-porting
description: Port an existing Brotato mod to a newer game or ModLoader build — inventory the old mod, rebuild bundled dependencies, migrate ContentLoader packs to NewContentLoader, update stale script extensions and runtime APIs, and verify with content smoke, gameplay playtests, and content audits. Use when updating an old mod for 1.2.0.6, replacing ContentLoader with NewContentLoader, fixing a mod that broke after a game update, or separating original behavior from a port regression.
---

# Brotato Porting

A port is a migration with acceptance tests, not a sequence of hotfixes. An old mod may work in the
abstract and still fail on the current build because a parent script changed, a dependency bundled
with the Workshop item is stale, or a content ID now collides with new game data. Find those items
before editing, and keep the original source as the baseline for every behavior decision.

**No-trust fallback:** this skill adds no scripts of its own. Its validation, build, content-smoke,
and gameplay-playtest steps use helpers in the `brotato-test-and-publish` skill; if repository scripts
cannot be run, use that skill's manual fallback instructions instead.

## When to use

- Port an existing mod to a newer Brotato / ModLoader build.
- A mod that worked before now throws parse errors, missing-method errors, or load-order failures.
- Replace `Darkly77-ContentLoader` with `Yoko-NewContentLoader` (NCL) or direct set-based
  registration.
- The user wants to know whether a behavior is original or a port regression.
- A seemingly small data value (a health threshold, a tier progression, a tooltip) is suspected of
  being wrong.

## Core rules

1. **Baseline before edits.** Record the source mod, source game and ModLoader versions, and the
   target versions. Keep a read-only copy of the original source and diff the port against it.
   Check the original source before calling behavior a port regression.
2. **Inventory all moving parts.** Dependencies, bundled mods, content registration, extension
   targets, assets, optional interop, and player-facing counts. A stale parent signature or missing
   dependency is a migration item, not a one-off bug.
3. **Separate migration from balance.** If the original data has an odd value, preserve or correct
   it deliberately. Compare to the vanilla analog and ask before changing balance. Do not invent a
   custom effect class for what is only a wrong data value.
4. **Verify the live run.** A content smoke only proves registration and unlock state. Use the
   `brotato-test-and-publish` gameplay playtest for runtime-only paths such as summons, clones,
   projectiles, animation tracks, and item triggers.

## Workflow

### 1. Snapshot and baseline

- Record source and target: game version, ModLoader version, mod version, manifest dependencies, and
  the player-facing content counts.
- Snapshot the source mod. Note which dependencies are bundled inside the old Workshop item and
  which are separate subscriptions.
- Record the source mod's expected behaviors, especially the ones the user mentions. Diff the
  current port against the source before deciding that a value is a port bug. Some original data is
  already odd; fixing it is a deliberate balance decision, not a migration necessity.

### 2. Inventory the port

Use `references/porting-checklist.md` to inventory:

- content registration (old framework, content data, item sets, update data, custom effect keys);
- dependencies and bundled mods, plus their `compatible_game_version`;
- every script extension and the parent path it extends;
- content IDs, tier chains, set IDs, challenge IDs, and per-character starting weapons;
- assets and translation references that point outside the mod;
- optional crossovers or other references to mods that may not be installed.

### 3. Rebuild the dependency model

Old Workshop items often contain modified copies of dependencies. Treat those copies as source
material:

- Extract a modified bundled dependency into its own mod directory with its own manifest. Do not
  copy it into the ported mod's zip.
- Decide whether each dependency is still needed on the current build. Drop obsolete UI or compatibility
  dependencies when the current game provides the behavior.
- Update the ported mod's `manifest.json` dependencies, optional dependencies, and compatibility
  fields. Never vendor current dependencies.
- Migrate the content framework per `references/content-loader-to-ncl.md`. For NCL, verify the field
  list against the installed NCL version, not an old doc.

### 4. Migrate content registration

- Replace old `content_data/*.tres` load calls, or map them to NCL arrays. Include **every weapon
  tier**, not just the first tier; preserve tier links and starting-weapon mappings.
- Normalize IDs before testing: numeric set IDs can break hash generation; duplicate challenge or
  item IDs can overwrite or confuse registration. Validate ID uniqueness across the ported content.
- If content was previously registered through an old framework, remove the old framework call and
  the old framework dependency unless something else uses it.
- Handle optional interop without hard references: a `res://mods-unpacked/Other-Mod/...` resource
  path in a `.tres` or script makes the optional mod mandatory. Resolve optional content at runtime
  when the other mod is present.

### 5. Port behavior and assets

Use `references/version-deltas.md` as a starting list of observed API changes; verify every current
signature in the recovered game project.

- Update extension targets and parent signatures. A parent method that changed arity or parameter
  types is a parse failure, not a runtime bug.
- Remove dead extensions whose target behavior no longer exists. Keep an extension only when the
  current build still has the target.
- Update effect keys and statistics lookups to the current hashed APIs. Initialize custom effect
  keys where the current player/dummy effect dictionaries expect them.
- Update spawn, pooling, and animation APIs. Old animation method tracks, removed movement behaviors,
  and missing helper methods must be replaced with current methods or deliberate no-ops.
- Re-home sound, icon, and other asset paths that moved in the game. Rebuild `.import` caches for
  assets that remain in the mod.

### 6. Verify

- Run static validation and build the zip with `brotato-test-and-publish`.
- Run the content smoke. It proves configured resources exist and are active.
- Run the gameplay playtest with a scenario that reaches the changed code. For a summon/clone port,
  use the summoner character and the item or weapon that creates the clone. Inspect `godot.log` and
  `modloader.log`; fix every unignored error.
- Audit the content:
  - duplicate IDs, tier chains, and starting-weapon references;
  - numeric IDs and hash assertions;
  - tier progressions compared to the source and the vanilla analog (for example, a health
    threshold that decreases at the best tier while the chance increases);
  - player-facing counts: unique `weapon_id` families vs tier resources vs hidden helper weapons;
  - tooltip and effect values, especially thresholds and percentages.
- Test the packaged loop with subscribed zips, not local unpacked folders.

### 7. Report

Return a concise porting report:

- source and target versions;
- what was dropped, unbundled, or replaced;
- content registration before/after and ID fixes;
- runtime API/extension fixes;
- verification evidence (validation, content smoke, playtest with the scenario used, packaged test);
- known issues or behavior deliberately left as the original had it.

## Pitfalls

- **Carrying obsolete bundled dependencies forward.** A modified ContentLoader/Brotils/ExpandedChallenges
  copy inside the old item may be the reason the port fails to load.
- **Numeric set IDs.** Current hash generation asserts on some numeric IDs. Use descriptive string
  IDs and update every `set_id` reference.
- **Duplicate content IDs.** Duplicate challenge IDs (for example between D0 and D5 files) can survive
  static reference checks. Validate unique IDs across the ported content.
- **Assuming old content data is complete.** Include all tiers and per-character starting weapons;
  missing chains look like random inventory failures later.
- **Hard optional references.** Optional crossover resources must not make an absent mod load-fatal.
- **Treating content smoke as a run test.** It passed while real runtime errors still existed; the
  playtest is what exercises spawning and animation paths.
- **Calling original behavior a port bug.** The baseline diff and the vanilla analog settle it.
  If the source value is odd, correct it deliberately and note that decision.
- **Over-fitting to one mod.** Extatonion is a useful worked example of ContentLoader migration and
  runtime API churn, but the inventory and verification rules apply to any port.

## References

- `references/porting-checklist.md` — inventory, migration, and acceptance checklist with a report
  template.
- `references/content-loader-to-ncl.md` — ContentLoader → NewContentLoader mapping, NCL 1.5.0
  fields, and ID/count pitfalls.
- `references/version-deltas.md` — observed 1.1.9.3 → 1.2.0.6 API and framework changes, with
  verification advice.
