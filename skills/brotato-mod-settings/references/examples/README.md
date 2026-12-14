# Settings examples

Semantically equivalent reference scripts adapted from the reference mods used to research
this suite.

| File | Adapted from | Technique |
|---|---|---|
| `references/examples/big_map/mod_main.gd` | `Tinki-BigMapSolo2/mod_main.gd` | full ModOptions client: deferred registration, retry loop, option definitions, `get_value`/`set_value` helpers |
| `references/examples/improved_tooltips/config_io.gd` | `_wl-ImprovedTooltips/mod_main.gd` | direct per-mod JSON IO via `_ModLoaderFile.get_json_as_dict` and `ModConfig.new` (internal API — prefer `ModLoaderConfig` in new mods) |

For the settings *UI* registration lifecycle traps (widget re-sync, `enum_` prefix, node path)
see `references/modoptions-client.md`; for the schema and config-file side see `references/config-api.md`.

The reference mods' own files are not bundled: only these adapted examples and the snippets in
the markdown are shipped with the skill.
