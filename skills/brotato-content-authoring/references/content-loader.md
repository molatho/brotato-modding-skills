# ContentLoader (Darkly77-ContentLoader)

An established content framework. Prefer it — or NewContentLoader — over hand-rolled registration
for anything beyond one simple resource.

- Mod id: **`Darkly77-ContentLoader`**
- Source repo: <https://github.com/BrotatoMods/Brotato-ContentLoader> (mod folder inside:
  `root/mods-unpacked/Darkly77-ContentLoader`)
- Requires: **`Darkly77-Brotils`** — <https://github.com/BrotatoMods/Brotato-Brotils>
  (mod folder inside: `root/mods-unpacked/Darkly77-Brotils`)
- Compatibility: check the dependency's `manifest.json` `compatible_game_version` (and its
  Workshop page) against the user's game build. Framework manifests can lag behind game updates;
  do not assume.

## Get it (workspace layout)

```bash
python scripts/workspace.py deps add https://github.com/BrotatoMods/Brotato-ContentLoader <workspace>
python scripts/workspace.py deps add https://github.com/BrotatoMods/Brotato-Brotils <workspace>
```

Use the PowerShell/bash equivalents when those are the scripts available. `deps add` shallow-clones
the repos into `.deps/` and links the mod folders into `mods-unpacked/` so the editor sees them;
it warns while `Darkly77-Brotils` is still missing. Record them in your own `manifest.json`:

```json
"dependencies": ["Darkly77-ContentLoader"]
```

Brotils arrives through ContentLoader's own manifest; add it to your `dependencies` too only if
you call into Brotils directly. Never copy the dependency into your mod or zip. For packaged
testing both need to be subscribed on the Workshop (or their zips placed in the workshop project
folder).

## Use it

ContentLoader registers a node under the ModLoader autoload. Get it from `_ready()` (after mods
have been added) and load your `ContentData` resources:

```gdscript
func _ready() -> void:
    var content_loader = get_node("/root/ModLoader/Darkly77-ContentLoader/ContentLoader")
    content_loader.load_data(
        "res://mods-unpacked/MyName-CoolThing/content_data/items.tres",
        "MyName-CoolThing"
    )
    content_loader.load_data(
        "res://mods-unpacked/MyName-CoolThing/content_data/weapons.tres",
        "MyName-CoolThing"
    )
```

Each `.tres` passed to `load_data` is a **`ContentData`** resource provided by the dependency.
Its arrays accept your normal `.tres` resources:

| Array | Contents |
|---|---|
| `items`, `weapons`, `characters` | your `ItemData`, `WeaponData`, `CharacterData` |
| `weapons_characters` | per-character weapon lists |
| `sets`, `challenges`, `upgrades`, `consumables`, `elites`, `difficulties` | the matching resource types |
| `debug_items`, `debug_weapons` | resources always added for testing |

Create the `ContentData` resource from the dependency's script (or duplicate its `EXAMPLE.tres`),
put the resource files into the arrays, and save it under your mod's `content_data/` folder.
A local equivalent of the call site is `references/examples/content_loader/content_loader_usage.gd`.

## When it makes sense

- **Use it** when adding characters, items, weapons, sets, upgrades, challenges, consumables,
  elites or difficulties — especially more than one — so the framework handles registration.
- **No-framework set-based registration** (see `references/registration.md`) is acceptable for a
  single resource when you deliberately want a mod with no dependencies.
- Do not use both frameworks for the same content; pick one and be consistent.
