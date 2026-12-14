# Publishable mod zip layout

The loader mounts a mod with `ProjectSettings.load_resource_pack(abs_path, false)`. Vanilla files win on collision; the mod adds files under `res://mods-unpacked/<id>/`.

## Layout

```text
MyMod.zip
├── .import/                              # ONLY your own assets' .import files
└── mods-unpacked/
    └── MyName-MyMod/                     # MUST equal namespace-name
        ├── manifest.json                 # required
        ├── mod_main.gd                   # required, extends Node
        ├── overwrites.gd                 # optional
        ├── extensions/                   # convention for script extensions
        │   └── …
        ├── translations/                 # <name>.csv + <name>.<lang>.translation
        ├── content/                      # .tres / .tscn / .webp payload
        └── assets/
```

The zip root mirrors the Godot project root. The loader validates the layout by diffing `res://mods-unpacked/` before and after the mount; wrong layout ⇒

```
FATAL  ModLoader:File: The mod zip at path "…" does not have the correct file structure.
```

## `.import` rules

- Needed **only if you ship custom assets** (PNG, WebP, OGG, …).
- Include only your own assets' `.import` entries — never vanilla ones.
- Without them, custom textures do not resolve and render as missing.
- Prefix custom asset filenames with your mod name (e.g. `coolthing_weaponicon.png`) so they are findable in `.import`.
- In the editor these entries are generated on import; copy them from `<project>/.import/` into the zip's `.import/`.

## What NOT to include

- Dependency mods. They are declared in `manifest.json` and subscribed separately.
- Vanilla files — they cannot override anything (packs mount with `replace_files=false`) and only inflate the zip.
- `project.godot`, `main.tscn`, or any decompiled Brotato source.

## `.pck` alternative

The loader accepts `.zip` and `.pck` files. Workshop mods in the wild ship `.zip`; prefer `.zip`.

## Testing before publishing

The zip must be placed in a **subscribed** workshop folder:

```
…/steamapps/workshop/content/1942280/<publishedfileid>/<anything>.zip
```

The folder name is filtered with `int(folder_name) in steam.getSubscribedItems()`, so a folder named `test` is silently skipped. Publish once (unlisted is fine), subscribe, then overwrite the zip in that folder on each build. Verify in `%APPDATA%\Brotato\logs\modloader.log`:

```
SUCCESS ModLoader:File: MyMod.zip loaded.
INFO    ModLoader:Loader: Initializing -> MyName-MyMod
```

Full test and publish steps are in the `brotato-test-and-publish` skill.
