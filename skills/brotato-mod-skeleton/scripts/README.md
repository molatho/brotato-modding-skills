# Manual fallback — manifest validation

The files in this directory are conveniences. If you or the user do not want to execute code from
this repository, check the mod by hand with these steps. They reproduce the loader rules used by
`brotato-test-and-publish`'s runtime/static checks and by the duplicated `validate_manifest`
scripts.

1. Confirm the target is a folder containing `manifest.json` and `mod_main.gd`.
2. Confirm the folder name is exactly `<namespace>-<name>`.
3. Confirm `manifest.json` parses as JSON (for example with
   `python -m json.tool manifest.json`, `jq . manifest.json`, or
   `Get-Content manifest.json -Raw | ConvertFrom-Json`).
4. Check the root keys — all must be present:
   `name`, `namespace`, `version_number`, `description`, `website_url`, `dependencies`, `extra`.
5. Check `extra.godot` keys — all must be present:
   `authors`, `compatible_mod_loader_version`, `compatible_game_version`.
6. Check identity rules:
   - `namespace` and `name` each match `^[A-Za-z0-9_]{3,}$` (letters, digits, underscore;
     at least 3 characters; no hyphens or spaces inside a half).
   - `version_number` is strict `x.y.z` semver (no leading-zero components, no suffix), at most
     16 characters.
   - The mod id is `namespace-name`, has exactly one hyphen, and matches the folder name.
7. Check relationship arrays (`dependencies`, `optional_dependencies`, `incompatibilities`,
   `load_before`) when present:
   - each entry is a string id in `namespace-name` form with exactly one hyphen, at least 7
     characters, and valid namespace/name halves;
   - no entry equals this mod's own id;
   - no id appears in two different relationship arrays (the loader checks
     dependencies/incompatibilities, optional_dependencies/dependencies,
     optional_dependencies/incompatibilities, load_before/dependencies,
     load_before/optional_dependencies, and load_before/incompatibilities).
8. Warnings only (not loader-fatal, reported by the validator):
   - `mod_main.gd` does not declare `extends Node`;
   - `website_url` is empty;
   - `description` is empty;
   - `extra.godot.config_schema` exists but is not an object.
9. Report every failed rule; the mod will fail to load if the manifest violates any of them.

For deeper checks beyond the manifest (literal `res://` targets, extension targets, translation
CSV/asset `.import` sidecars, import-cache files, and zip layout), use the manual fallbacks in the
`brotato-test-and-publish` skill's `scripts/README.md`.
