# Brotato Modding Skills

A skill suite for agents that develop Brotato mods (Godot 3.6 · built-in Mod Loader 6.3.0 · game 1.2.0.6).

## Install

```bash
npx skills add molatho/brotato-modding-skills
```

Install a single skill:

```bash
npx skills add molatho/brotato-modding-skills --skill brotato-script-extension -a claude-code
```

## Skills

| Skill | Workflow |
| --- | --- |
| `brotato-modding-guide` | Orient the user: which skill to use, where they are, and the next steps from idea to published mod |
| `brotato-workspace` | Opt-in workspace layout: `.game/` project, `mods-unpacked/` sources, `.import/` staging, `.tools/` toolchain, `dist/` zips; git-cloned dependency mods linked into `mods-unpacked/` |
| `brotato-mod-setup` | Bootstrap tools (Steam library discovery, pinned/verified GodotSteam + GDRE), copy `steam_data.json`/`steam_appid.txt`, recover `Brotato.pck`, boot the project |
| `brotato-mod-skeleton` | Scaffold a mod: `manifest.json` rules, `mod_main.gd`, dependency + zip layout |
| `brotato-porting` | Port an existing mod to the current game build: inventory, unbundle dependencies, migrate ContentLoader to NewContentLoader, update runtime APIs, verify |
| `brotato-script-extension` | Patch vanilla behaviour with `extends "res://…"` extensions |
| `brotato-content-authoring` | Add items, weapons (4-tier chains), characters; set-based registration, ContentLoader/NewContentLoader, character-body extensions |
| `brotato-effects` | Author effects from the vanilla key registry, or a custom `Effect` subclass |
| `brotato-ui-modding` | Inject nodes/tabs into vanilla menus; restyle tooltips and labels |
| `brotato-mod-settings` | `config_schema` + `ModLoaderConfig`, and ModOptions tab registration (ModOptions recommended for player-facing settings) |
| `brotato-test-and-publish` | Validate references/imports, build the zip, isolated test launches with content smoke and gameplay playtest modes, CSV import, packaged loop, publish |

## Layout

```
skills/<skill-name>/SKILL.md               # required entry point (skills CLI discovers these)
skills/<skill-name>/references/*.md        # reference material, read on demand
skills/<skill-name>/references/examples/   # example GD scripts / resources cited by the docs
skills/<skill-name>/scripts/               # multi-language scripts for that skill
```

Example files are bundled per skill: copies semantically equivalent to the reference mods'
(and vanilla) files cited in the documentation, so the docs are self-contained without the
original mods installed.

Each skill carries its own `references/` and `scripts/`, so installing one skill is
self-contained (the skills CLI copies a single skill folder, so nothing is shared across
skills).

## Scripts

Scripts ship as three equivalent implementations so a skill can run whichever works in the
agent's environment:

- `validate_manifest.{py,ps1,sh}` — loader-rule manifest validation (in `brotato-mod-skeleton` and duplicated in `brotato-test-and-publish`)
- `validate_mod.{py,ps1,sh}` — res:// reference/extension target, asset/CSV sidecar, and import-cache checks
- `build_mod.{py,ps1,sh}` — zip builder that adds referenced `.import/` cache files and verifies the packaged layout
- `launch_test.{py,ps1,sh}` — isolated-profile test launcher (creates `steam_appid.txt`, fullscreen/low-volume settings, content-smoke and gameplay-playtest modes, log scanning)
- `import_assets.{py,ps1,sh}` — editor-based CSV translation import waiter
- `bootstrap_tools.{py,ps1,sh}` — Steam library discovery + pinned/checksummed GDRE/GodotSteam download, extraction, `steam_data.json`/`steam_appid.txt` copy
- `workspace.{py,ps1,sh}` — opt-in workspace layout, editor links, dependency cloning/linking, import staging

All variants of a given script have the same positional arguments (PowerShell uses `-Name` flags)
and the same exit codes: 0 success, 1 validation failure, 2 usage/IO error. The manifest validator lives in
`brotato-mod-skeleton/scripts/` and, because skills install independently, is duplicated in
`brotato-test-and-publish/scripts/`.

Each `scripts/` directory also includes a `README.md` with step-by-step manual fallbacks for
environments that do not want to execute scripts from this repository.

## Source material

The research this suite is built from lives in `.input/` (gitignored, not published):

- `.input/BROTATO_MODDING_GUIDE.md` — the primary guide (~1,140 lines).
- `.input/research/modding-docs.md` — independent companion reference.
- `.input/research/effect-keys.txt` — 209 extracted stat/effect keys.
- `.input/vanilla/` — decompiled Brotato project (grep this for vanilla paths).
- `.input/mods/` — the six reference Workshop mods.

The reference files are the published form of that research: `.input/` is only needed
while developing the skills, not when using them.
