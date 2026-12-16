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
| `brotato-workspace` | Opt-in workspace layout: `.game/` project, `mods-unpacked/` with multiple own mods, per-mod playtest recipes/publish metadata/changelogs, `.import/` staging, `.tools/` toolchain, `dist/` zips; `mods list/new`; git-cloned dependency mods linked into `mods-unpacked/` |
| `brotato-mod-setup` | Bootstrap tools (Steam library discovery, pinned/verified GodotSteam + GDRE), copy `steam_data.json`/`steam_appid.txt`, recover `Brotato.pck`, boot the project |
| `brotato-mod-skeleton` | Scaffold a mod: `manifest.json` rules, `mod_main.gd`, dependency + zip layout |
| `brotato-porting` | Port an existing mod to the current game build: inventory, unbundle dependencies, migrate ContentLoader to NewContentLoader, update runtime APIs, verify |
| `brotato-script-extension` | Patch vanilla behaviour with `extends "res://…"` extensions |
| `brotato-content-authoring` | Add items, weapons (4-tier chains), characters; set-based registration, ContentLoader/NewContentLoader, character-body extensions |
| `brotato-effects` | Author effects from the vanilla key registry, or a custom `Effect` subclass; stat effectiveness / `gain_stat_*` pseudo-stats |
| `brotato-progression` | Author challenges and unlock rewards, character-win detection, starting kits (automatic effects vs choices), unique/tier/item conventions, weapon classes and scaling, stat effectiveness |
| `brotato-ui-modding` | Inject nodes/tabs into vanilla menus; restyle tooltips and labels |
| `brotato-mod-settings` | `config_schema` + `ModLoaderConfig`, and ModOptions tab registration (ModOptions recommended for player-facing settings) |
| `brotato-test-and-publish` | Validate references/imports, build zips (excluding `.brotato-*` metadata), isolated target or all-mods test launches with content smoke, gameplay playtest, and progress/challenge modes, fresh-profile reset, unrelated-mod scan isolation, per-mod recipes, CSV import, packaged loop |
| `brotato-publish` | Publish a built zip: preflight, first upload/update via a headless GodotSteam uploader, preview/tags/visibility, existing-title preservation, manual `WORKSHOP.md` scaffold, per-mod `.brotato-publish.json` bookkeeping, official uploader/branch fallback |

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
- `validate_mod.{py,ps1,sh}` — res:// reference/extension target, asset/CSV sidecar, and import-cache checks; `--all` runs every own mod
- `build_mod.{py,ps1,sh}` — zip builder that adds referenced `.import/` cache files, excludes `.brotato-*` metadata, verifies the packaged layout, and can build all own mods
- `launch_test.{py,ps1,sh}` — isolated-profile test launcher (creates `steam_appid.txt`, fullscreen/low-volume settings, per-mod or all-mods profile, per-mod test recipe, content-smoke/gameplay-playtest/progress modes, fresh-profile reset, temporary ModLoader `disabled_mods` isolation, log scanning)
- `publish_mod.{py,ps1,sh}` — Workshop preflight/upload/record/page-scaffold helper; maintains per-mod `.brotato-publish.json`, preserves existing titles, and drives a headless GodotSteam uploader (official GUI/branch fallback)
- `import_assets.{py,ps1,sh}` — editor-based CSV translation import waiter
- `bootstrap_tools.{py,ps1,sh}` — Steam library discovery + pinned/checksummed GDRE/GodotSteam download, extraction, `steam_data.json`/`steam_appid.txt` copy
- `workspace.{py,ps1,sh}` — opt-in workspace layout, editor links, `mods list/new`, dependency cloning/linking, import staging

All variants of a given script have the same positional arguments (PowerShell uses `-Name` flags)
and the same exit codes: 0 success, 1 validation failure, 2 usage/IO error. The manifest validator lives in
`brotato-mod-skeleton/scripts/` and, because skills install independently, is duplicated in
`brotato-test-and-publish/scripts/`.

Each `scripts/` directory also includes a `README.md` with step-by-step manual fallbacks for
environments that do not want to execute scripts from this repository.

## Multiple mods

The workspace is a modular monorepo: real mod folders live under `mods-unpacked/`, each with its own
manifest, version, changelog (`docs/mods/<ModId>/CHANGELOG.md`), and playtest recipe
(`mods-unpacked/<ModId>/.brotato-playtest.json`). Work on `main`; longer work uses
`mod/<ModId>/<topic>` branches; releases are tagged `<ModId>@<version>` matching the manifest.
Testing supports an isolated target plus required dependencies (`launch_test --mod <ModId>`), all
mods at once (`--all-mods`), progress/challenge checks (`--progress`) with `--fresh-profile`, and
scan isolation that temporarily disables unrelated mods in the ModLoader editor options profile.
Publishing metadata is also per mod (`mods-unpacked/<ModId>/.brotato-publish.json`), maintained by
`brotato-publish`; `WORKSHOP.md` holds the manual page copy. See
[the multi-mod workflow](skills/brotato-workspace/references/multi-mod.md).

## Source material

The research this suite is built from lives in `.input/` (gitignored, not published):

- `.input/BROTATO_MODDING_GUIDE.md` — the primary guide (~1,140 lines).
- `.input/research/modding-docs.md` — independent companion reference.
- `.input/research/effect-keys.txt` — 209 extracted stat/effect keys.
- `.input/vanilla/` — decompiled Brotato project (grep this for vanilla paths).
- `.input/mods/` — the six reference Workshop mods.

The reference files are the published form of that research: `.input/` is only needed
while developing the skills, not when using them.
