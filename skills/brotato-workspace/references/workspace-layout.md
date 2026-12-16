# Workspace layout — specification

The layout this suite proposes (only when the user agrees) and records in `.brotato.json`.

## Paths

| Path | Contents | Committed? | Who writes it |
|---|---|---|---|
| `.game/` | Recovered Godot 3.6 project: `project.godot`, `steam_data.json`, `main.tscn`, `singletons/`, `addons/mod_loader/`, … | no | `brotato-mod-setup` (GDRE recovery) |
| `.game/mods-unpacked` | Editor view of the mods, `res://mods-unpacked/` — junction/symlink to `../mods-unpacked`, or a synced copy | no (inside `.game`) | `workspace init`/`link` or `sync` |
| `.game/.import/` | Godot's own import cache for the whole project | no | Godot editor |
| `mods-unpacked/` | Mod sources, one folder per `<namespace>-<name>`: `manifest.json`, `mod_main.gd`, `.brotato-playtest.json`, `.brotato-publish.json`, `extensions/`, `content/`, `ui/`, `translations/`, asset files + their `<asset>.import` sidecars | yes | the modder and the skills (`mods new` scaffolds a minimal shell) |
| `.tools/` | GDRE, GodotSteam editor, steamcmd, Steam Workshop downloader, scratch downloads | no | `brotato-mod-setup` / the modder |
| `.deps/` | Git clones of dependency mod repositories; each mod folder inside is linked into `mods-unpacked/` | no | `workspace deps add` / `deps sync` |
| `.import/` | Staging: only the compiled import-cache files referenced by the mods' `.import` sidecars, for the zip root | no | `workspace stage-imports` |
| `dist/` | Built mod zips | no | packaging |
| `docs/` | Optional notes, design docs, per-mod `docs/mods/<ModId>/CHANGELOG.md`, and `WORKSHOP.md` page copy | user's choice (commit per-mod changelogs/page copy) | the modder / `mods new` / `brotato-publish --workshop-page` |
| `.brotato.json` | Layout marker + `deps` array of dependency repository URLs | yes | `workspace init`, `deps add`, or the agent for custom layouts |
| `.gitignore` | Ignores `.game/`, `.tools/`, `.import/`, `dist/`, `.deps/` and the emitted dependency link names | yes | `workspace init` / `deps` |

`.brotato-playtest.json` and `.brotato-publish.json` inside a mod folder are developer metadata;
`brotato-test-and-publish`'s build script excludes all `.brotato-*` files from release zips.

## `.brotato.json`

Standard layout, as written by `init`:

```json
{
  "layout": "standard",
  "paths": {
    "game": ".game",
    "tools": ".tools",
    "mods": "mods-unpacked",
    "import": ".import",
    "dist": "dist",
    "deps": ".deps"
  },
  "editor_mods": "link",
  "deps": []
}
```

`deps` is the list of dependency git repository URLs (not mod ids — those live in each mod's
`manifest.json`). It is written by `deps add` and read by `deps sync`; `init` creates it empty.

Custom layout (the user chose their own folders) — the agent writes it; the standard scripts do
not apply:

```json
{
  "layout": "custom",
  "paths": {
    "game": "game",
    "tools": "tools",
    "mods": "mods-unpacked",
    "import": ".import",
    "dist": "dist",
    "deps": ".deps"
  },
  "editor_mods": "sync",
  "deps": []
}
```

`paths` keys used by the suite: `game`, `tools`, `mods`, `import`, `dist`, `deps`. All are relative to
the workspace root. `editor_mods` is `"link"` or `"sync"`.

## Editor link / sync

- **link** — `.game/mods-unpacked` is a junction on Windows (`mklink /J`; no admin needed) or a
  symlink elsewhere (`ln -s ../mods-unpacked`). Godot 3.6's `DirAccess` resolves symlinked
  directories when it scans a folder, so the editor lists and loads `res://mods-unpacked/…`.
  Import sidecars are written next to assets (i.e. into the real workspace `mods-unpacked/`).
- **sync** — `.game/mods-unpacked` is a real directory; `sync` copies the workspace
  `mods-unpacked/` into it (additive, stale files are kept). Import sidecars are written in
  `.game/mods-unpacked/`; `stage-imports` scans both places.

## Scripts

All three scripts accept the same commands and arguments and return the same exit codes
(0 success, 1 failure, 2 usage/root problem).

```bash
python  scripts/workspace.py  init  <workspace> [--no-link]
powershell -ExecutionPolicy Bypass -File scripts/workspace.ps1 init <workspace> [-NoLink]
bash    scripts/workspace.sh  init  <workspace> [--no-link]
```

| Command | Effect |
|---|---|
| `init` | Create dirs + `.brotato.json` + `.gitignore` entries + editor link (skip link with `--no-link` / `-NoLink`) |
| `link` | (Re)create `.game/mods-unpacked` → `../mods-unpacked` |
| `sync` | Copy `mods-unpacked/` into `.game/mods-unpacked/` (fallback when linking is not used) |
| `check` | Verify the layout; exit 1 for missing required items, warns for missing `project.godot` / `steam_data.json` |
| `stage-imports` | Read `*.import` sidecars under your own mods (dependency links are skipped), copy each referenced `res://.import/…` file from `.game/.import/` into the workspace `.import/` |
| `deps add <url>` | Git-clone a dependency repository into `.deps/<owner>-<repo>/`, link its mod folders into `mods-unpacked/`, record the URL in `.brotato.json`, and warn about missing required dependencies |
| `deps sync` | Clone missing repositories listed in `.brotato.json`, `git pull --ff-only` the existing ones, then link and check |
| `deps link` | (Re)create the dependency links from the repo clones already under `.deps/` (no network) |
| `deps list` | Show the listed repositories (cloned or not) and the current dependency links |
| `mods list` | Show real own mods (dependency links skipped): version, required/optional deps, missing required deps, playtest recipe state and id/folder mismatches |
| `mods new <Namespace> <Name>` | Create a minimal own-mod shell: manifest, `mod_main.gd`, `.brotato-playtest.json`, `.brotato-publish.json`, and `docs/mods/<Id>/CHANGELOG.md` |

## Dependencies

A dependency mod is provided without shipping it: the repository is cloned to
`.deps/<owner>-<repo>/`, and every folder with `manifest.json` + `mod_main.gd` found inside is
linked into `mods-unpacked/<ModId>/` (junction on Windows / symlink elsewhere). The links are
generated and gitignored; your own mod folders stay real directories, and the editor sees both
through `.game/mods-unpacked` → `../mods-unpacked`.

- URLs are kept in `.brotato.json` (its `deps` array; commit it); `.deps/` is gitignored.
- `deps add` / `deps sync` / `deps link` also scan every `manifest.json` under `mods-unpacked/`
  (your mods and the linked dependencies) and warn about `dependencies` ids that have no matching
  folder. Example: adding `Darkly77-ContentLoader` warns `Darkly77-ContentLoader -> Darkly77-Brotils`;
  add the Brotils repository to satisfy it.
- Repository layouts differ; the scanner looks for `manifest.json` next to `mod_main.gd`, links
  it under `namespace-name` read from that manifest, and so handles both
  `root/mods-unpacked/<ModId>/` layouts and repo-root mods (e.g. NewContentLoader). A zip
  extracted under `.deps/<name>/` followed by `deps link` works too.
- Dependencies in `.deps/` are only for the editor loop. The Steam build loads subscribed Workshop
  items, so subscribe to the dependency for packaged testing; never include dependency mods in
  your zip or commit copies of them.

Common dependency repositories (prefer these to re-implementing their job, where they fit):

| Mod id | Repo | Needs | Use when |
|---|---|---|---|
| `dami-ModOptions` | <https://github.com/BrotatoMods/Brotato-Mod-Options> | — | player-facing settings |
| `Darkly77-ContentLoader` | <https://github.com/BrotatoMods/Brotato-ContentLoader> | `Darkly77-Brotils` | adding content at scale |
| `Darkly77-Brotils` | <https://github.com/BrotatoMods/Brotato-Brotils> | — | required by ContentLoader |
| `Yoko-NewContentLoader` | <https://github.com/CYoJkoY/Yoko-NewContentLoader> | — | alternative content framework |

Check each repo's `compatible_game_version` before adopting it; skip a dependency when it adds nothing.

## How the rest of the suite uses it

1. At the workspace root, look for `.brotato.json`.
2. If present, resolve paths from `paths` (e.g. mods dir = `<root>/<paths.mods>`, game project
   = `<root>/<paths.game>`). If absent, use the standard names and confirm with the user rather
   than guessing.
3. Never hard-code `.game`/`mods-unpacked` when the marker says otherwise.

## Packaging notes

A mod zip built from this workspace is:

```text
<ModId>.zip
├── .import/                     # from workspace .import/ (the files stage-imports copied)
└── mods-unpacked/<ModId>/…      # the mod folder, including its <asset>.import sidecars
```

`.import/` in the workspace is only staging for these cache files; `dist/` holds the finished
zips. Dependency links are not packaged; declare dependencies in the mod's `manifest.json` and
subscribe to them on the Workshop. See the `brotato-test-and-publish` skill for the test and
publish workflow.
