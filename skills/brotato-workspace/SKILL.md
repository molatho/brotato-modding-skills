---
name: brotato-workspace
description: Propose and (only if the user agrees) scaffold a Brotato modding workspace — .game/ for the recovered Godot project, mods-unpacked/ for multiple own mods, per-mod playtest recipes and changelogs, .import/ staging, .tools/ for GDRE and GodotSteam, dist/ for built zips, and a .brotato.json marker — link mods into the game project for editor testing, create/list mods, and fetch dependency mods from git. Use when starting a Brotato modding workspace, deciding where files should live, asking for a folder structure, working on several mods in one repository, creating another mod, adding a dependency mod, or when another skill needs the workspace paths.
---

# Brotato Workspace

A **workspace** is the folder that holds the recovered game project, the toolchain, and your mod sources. This skill proposes a standard layout and, only if the user selects it, creates it and records the choice so every other skill uses the same paths.

**Do not create any folders, marker, or link before the user explicitly agrees.**

**No-trust fallback:** if the user or environment won't run scripts from this repository, use the
manual step-by-step instructions in `scripts/README.md` instead of the workspace scripts.

## Proposed layout

```
<workspace>/
├── .brotato.json            # layout marker: chosen paths (commit this)
├── .gitignore               # ignores the generated folders
├── .game/                   # recovered Godot 3.6 project (generated, commit-excluded)
│   ├── project.godot
│   ├── steam_data.json
│   ├── mods-unpacked  ──▶ ../mods-unpacked      # junction/symlink (or synced copy)
│   └── .import/             # Godot's own import cache (generated)
├── .tools/                  # GDRE, GodotSteam, steamcmd, downloader (generated)
├── .deps/                   # git clones of dependency mod repositories (generated)
├── .import/                 # staging: import-cache files for packaged mods (generated)
├── mods-unpacked/           # your mods — the source of truth (commit this)
│   ├── <Namespace>-<Name>/  # your own mods (real folders)
│   │   ├── manifest.json
│   │   ├── mod_main.gd
│   │   ├── .brotato-playtest.json  # per-mod playtest recipe (committed, not zipped)
│   │   └── .brotato-publish.json   # per-mod Workshop bookkeeping (committed, not zipped)
│   └── <DepModId>           # dependencies: junction/symlink to .deps/... (gitignored)
├── dist/                    # built mod zips (generated)
└── docs/                    # optional; docs/mods/<ModId>/CHANGELOG.md + WORKSHOP.md per mod (commit)
```

Why each piece exists:

- **`.game/`** — the project recovered from `Brotato.pck` by `brotato-mod-setup`. Generated and huge: never commit it.
- **`mods-unpacked/`** — the canonical mod source; commit it. One folder per mod, named `<namespace>-<name>`.
- **`.game/mods-unpacked`** — how the Godot editor sees mods at `res://mods-unpacked/`. A directory junction (Windows) or symlink (macOS/Linux) to `../mods-unpacked`. Godot 3.6 resolves symlinked directories while scanning. This keeps the editor working while sources live at the workspace root.
- **`.tools/`** — downloaded binaries and temporary tool files (GDRE, GodotSteam editor, steamcmd, Steam Workshop downloader). Never commit.
- **`.deps/`** — git clones of dependency mod repositories (e.g. ContentLoader); see *Dependencies* below. Never commit.
- **`.import/`** — staging for the compiled import-cache files (`.stex`, etc.) of your mod assets that must go into the zip root. Godot's own cache is `.game/.import/`; `stage-imports` copies only the files your mods' `.import` sidecars reference. Never commit.
- **`dist/`** — built mod zips; never commit.
- **`.brotato.json`** — the machine-readable record of the choice, so the rest of the suite uses the same paths; its `deps` array lists dependency repository URLs so `deps sync` can restore them. Commit it.
- **`docs/`** — optional; only create it if useful to the user.

## When to use

- Starting a Brotato modding workspace, or the user asks where files should live.
- A workspace already contains `.brotato.json` or the standard folders and its paths are needed.
- Creating another mod, listing the mods in the workspace, or defining per-mod playtest recipes.
- Working on multiple mods independently in one central repository (branches, tags, per-mod changelogs).
- Another skill needs to know where the game project or mods are.

## Workflow

### 1. Detect before proposing

- `<workspace>/.brotato.json` exists → use its `paths` as-is; **do not scaffold again**.
- The standard folders already exist but there is no marker → ask whether to record the marker (`workspace init` will not overwrite files, but confirm anyway).
- No layout yet → go to step 2.

### 2. Propose, then ask

Show the tree above (or a short version) and ask the user to choose:

1. **Use the standard layout** (recommended) → step 3.
2. **Use a custom layout** → ask for their paths, record them in `.brotato.json` with `"layout": "custom"` and their `paths`, and do not run the standard scaffold.
3. **No layout** → use paths the user gives ad hoc; don't create anything.

Wait for an explicit answer before creating files. If the user doesn't answer, propose again rather than scaffolding.

### 3. Scaffold (only after "standard layout" is chosen)

Run whichever script works in your environment — all three take the same arguments and produce the same layout:

```bash
python  scripts/workspace.py  init  <workspace>
powershell -ExecutionPolicy Bypass -File scripts/workspace.ps1 init <workspace>
bash    scripts/workspace.sh  init  <workspace>
```

`init` creates `.game/ .tools/ .deps/ .import/ mods-unpacked/ dist/`, writes `.brotato.json`, appends the generated folders to `.gitignore`, and creates `.game/mods-unpacked` → `../mods-unpacked`.

Use `--no-link` (`-NoLink` in PowerShell) if linking is not wanted; then run `sync` after each source change instead. Show the user the output and the paths.

### 4. Verify

```bash
python  scripts/workspace.py  check  <workspace>
powershell -ExecutionPolicy Bypass -File scripts/workspace.ps1 check <workspace>
bash    scripts/workspace.sh  check  <workspace>
```

`check` exits 0 when the layout is complete; it warns if `.game/project.godot` or `steam_data.json` is still missing (expected before `brotato-mod-setup` runs).

### 5. Record and report

- The marker now carries the paths. Other skills read `.brotato.json` and use `paths.game`, `paths.mods`, `paths.tools`, `paths.import`, `paths.dist`, `paths.deps`; if no marker exists, fall back to the same relative names and confirm with the user.
- Tell the user what was created and that the next step is `brotato-mod-setup` (recover the game into `.game/`).

## Multiple mods

One workspace and one repository can hold several independent mods under `mods-unpacked/`. Use the
`mods` command group to discover and create them:

```bash
python  scripts/workspace.py  mods list [workspace]
powershell -ExecutionPolicy Bypass -File scripts/workspace.ps1 mods list [workspace]
bash    scripts/workspace.sh  mods list [workspace]

python  scripts/workspace.py  mods new <Namespace> <Name> [workspace]
powershell -ExecutionPolicy Bypass -File scripts/workspace.ps1 mods new <Namespace> <Name> [workspace]
bash    scripts/workspace.sh  mods new <Namespace> <Name> [workspace]
```

`mods list` shows only real own mods (not dependency links), with version, deps, missing required
deps, and recipe state. `mods new` creates a minimal shell plus a playtest recipe, publish
metadata, and per-mod changelog; follow `brotato-mod-skeleton` for the full folder/manifest details.
The folder name is the mod id; the manifest id must match.

The conventions that keep releases independent:

- Work on `main`; for longer or parallel work branch as `mod/<ModId>/<topic>` and merge back.
- Release tags are `<ModId>@<version>` matching the manifest version, e.g.
  `MyName-CoolThing@1.2.3`.
- Per-mod changelog: `docs/mods/<ModId>/CHANGELOG.md`.
- Per-mod playtest recipe: `mods-unpacked/<ModId>/.brotato-playtest.json` (excluded from zips).
- Per-mod publish metadata: `mods-unpacked/<ModId>/.brotato-publish.json` (excluded from zips; maintained by `brotato-publish`).
- Test with `brotato-test-and-publish`'s `launch_test --mod <ModId>` for isolated target tests or
  add `--all-mods` to load all workspace mods; `--progress --fresh-profile` checks challenge
  rewards/starting kits from a clean isolated save. Isolated target runs temporarily hide unrelated
  mods from ModLoader's editor-options scan and restore the profile afterward; see that skill for
  the recipe fields.
- Shared code should be its own local mod dependency, not a hidden shared folder.

Full workflow and release checklist: `references/multi-mod.md`.

## Dependencies (mods that require other mods)

A dependency (e.g. `Darkly77-ContentLoader`) must be present at `res://mods-unpacked/<ModId>/` in the editor loop. Do **not** copy it into your own mod or commit it. Clone it, and link its mod folder in:

- repos are cloned into `.deps/<owner>-<repo>/` (gitignored);
- every folder in the clone with `manifest.json` + `mod_main.gd` (for BrotatoMods repos, `root/mods-unpacked/<ModId>/`) is junction/symlinked to `mods-unpacked/<ModId>/`;
- those link names are appended to `.gitignore`; your own real mod folders in `mods-unpacked/` are untouched;
- repo URLs are recorded in the `.brotato.json` `deps` array (commit it).

Commands — same arguments in all three scripts:

```bash
python  scripts/workspace.py  deps add <git-url> [workspace]
powershell -ExecutionPolicy Bypass -File scripts/workspace.ps1 deps add <git-url> [workspace]
bash    scripts/workspace.sh  deps add <git-url> [workspace]

# other actions: deps sync (clone missing + pull), deps link (re-link clones), deps list
```

Example — ContentLoader plus its required dependency:

```bash
python scripts/workspace.py deps add https://github.com/BrotatoMods/Brotato-ContentLoader <workspace>
python scripts/workspace.py deps add https://github.com/BrotatoMods/Brotato-Brotils <workspace>
```

`deps add` links the new repo's mod folders and then reports any required dependency still missing from `mods-unpacked/` (adding ContentLoader alone warns `Darkly77-ContentLoader -> Darkly77-Brotils`). `deps sync` re-pulls everything listed in `.brotato.json`; `deps link` re-creates links from what is already under `.deps/`.

Notes:

- Repository layouts vary; the scripts find mods by scanning for `manifest.json` next to `mod_main.gd`, so a plain source checkout of a release or a zip extracted under `.deps/<name>/` works too (then run `deps link`).
- `.deps/` and the emitted `mods-unpacked/<DepId>` links are generated and ignored; only `.brotato.json` and your own mod folders are committed.
- Dependencies from `.deps/` serve the **editor loop only**. The Steam build loads subscribed Workshop mods, so for packaged testing subscribe to the dependency on the Workshop (or place its zip in the workshop content folder). Never bundle dependencies in your own mod zip; declare them in the manifest.
- A workspace created before dependency support: run `init` again (idempotent) to create `.deps/` and add it to `.gitignore`, then `deps add …`.
- The scripts only clone URLs they are given; there is no registry. If a required mod's source repo is unknown, ask the user or check the mod's Workshop/GitHub page.

Common dependency repositories — prefer these over re-implementing their job, where they fit:

| Mod id | Repo | Needs | Use when |
|---|---|---|---|
| `dami-ModOptions` | <https://github.com/BrotatoMods/Brotato-Mod-Options> | — | the mod has player-facing settings |
| `Darkly77-ContentLoader` | <https://github.com/BrotatoMods/Brotato-ContentLoader> | `Darkly77-Brotils` | adding content at scale (items, weapons, characters, …) |
| `Darkly77-Brotils` | <https://github.com/BrotatoMods/Brotato-Brotils> | — | required by ContentLoader |
| `Yoko-NewContentLoader` | <https://github.com/CYoJkoY/Yoko-NewContentLoader> | — | alternative content framework |

Check each dependency's `compatible_game_version` before adopting it. Skip a dependency when it adds nothing (no player-facing settings, or one trivial content resource).

## Editor integration

- **Link mode (default):** `.game/mods-unpacked` is a junction (Windows) or symlink (others) to `../mods-unpacked`. Edits in the workspace `mods-unpacked/` are instantly visible to Godot at `res://mods-unpacked/`. Import sidecars (`<asset>.import`) are generated inside the mod folder; Godot's cache stays in `.game/.import/`.
- **Sync mode (`--no-link`, then `sync`):** copies `mods-unpacked/` into `.game/mods-unpacked/` (additive; stale files are kept). In this mode the editor generates the `.import` sidecars under `.game/mods-unpacked/`; `stage-imports` scans both locations.
- Dependency links inside `mods-unpacked/` are traversed like normal folders by the editor (and, in sync mode, their contents are copied into `.game/mods-unpacked/`). `stage-imports` skips dependency links so their import cache does not end up in your packaging staging.

## Migrating an existing project

If the user already has a recovered project and mods, propose moving them (with confirmation) rather than deleting:

1. Move the recovered project into `.game/` (keep `project.godot`, `steam_data.json`).
2. Move mod folders into the workspace `mods-unpacked/`.
3. If `.game/mods-unpacked` is a real directory, move its contents into the workspace `mods-unpacked/` first, then remove the now-empty directory before running `init`/`link` (never delete a directory with unknown contents — ask first).
4. Move tools into `.tools/`.
5. Run `init` (or `link`) and `check`.

## Verification

- `check` exits 0.
- `.brotato.json` lists the expected paths; `mods-unpacked/` exists at the workspace root.
- `.game/mods-unpacked` is a link (or synced copy) and the editor sees `res://mods-unpacked`.
- Generated folders are listed in `.gitignore` and not committed.
- For dependencies: `deps list` shows listed repos and links; `deps add`/`deps sync` report no missing required dependencies.

## Pitfalls

- Scaffolding without consent — never.
- Creating `.game/mods-unpacked` as a link when a real directory with content is there; migrate first.
- Recovering the game again can replace `.game/`; re-run `link` afterwards.
- Confusing the two import caches: `.game/.import` is Godot's; workspace `.import/` is packaging staging (filled by `stage-imports`).
- In sync mode, forgetting to run `sync` before F5 means the editor sees a stale copy.
- Windows symlinks need privilege, but **junctions do not** — the scripts use a junction there.
- Copying a dependency into your own mod folder (or committing `.deps/` / the `mods-unpacked/<DepId>` links) — use `deps add` and let them stay generated.
- Bundling dependency mods in your own zip, or expecting `.deps/` to load in the Steam build (only Workshop subscriptions load there).

## References

- `references/workspace-layout.md` — detailed paths table, `.brotato.json` schema (standard and custom), dependency handling, script commands, and how other skills should resolve paths.
- `references/multi-mod.md` — modular monorepo workflow: creation, branches, release tags/changelogs, per-mod recipes, independent and all-at-once testing.
- `scripts/workspace.py`, `scripts/workspace.ps1`, `scripts/workspace.sh` — the scaffold, link/sync, check, stage-imports, deps, and mods scripts.
