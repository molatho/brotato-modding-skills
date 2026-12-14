# Supporting multiple game versions

Vanilla script paths and private members change between minor game versions. A mod that half-installs is worse than one that refuses to load. Detect the build and select a matching extension tree.

## Detection

`CrashReporter.VERSION` holds the game version (currently `"1.2.0.6"`).

Adapted from `_wl-ImprovedTooltips/mod_main.gd`; equivalent: `references/examples/improved_tooltips/mod_main.gd`:

```gdscript
func get_version() -> String:
    if CrashReporter == null:
        return "1.0"
    if CrashReporter.VERSION.begins_with("1.1.11"):
        return "legacy"
    if CrashReporter.VERSION.begins_with("1.2"):
        return "beta"
    return "current"
```

The mod ships parallel trees and installs from the selected one:

```text
extensions/
├── legacy/…      # 1.1.11.x
├── beta/…        # 1.2.x
└── current/…     # everything else
```

```gdscript
func _init():
    var dir = ModLoaderMod.get_unpacked_dir().plus_file(MOD_ID)
    var version = get_version()
    var extensions = []
    match version:
        "beta":
            extensions = ["main.gd", "singletons/item_service.gd", "ui/menus/shop/item_popup.gd"]
        "current":
            extensions = ["main.gd", "singletons/item_service.gd", "ui/menus/shop/item_popup.gd"]
        "legacy":
            extensions = ["main.gd", "singletons/item_service.gd", "items/global/weapon_data.gd"]
    for extension in extensions:
        ModLoaderMod.install_script_extension("%s/%s/extensions/%s" % [dir, version, extension])
```

## Guidance

- Declare every version you actually tested in the manifest array:
  ```json
  "compatible_game_version": ["1.2.0.5", "1.2.0.6"]
  ```
  It is informational and not enforced as a hard gate, but it tells users what you support.
- If no tree matches, prefer logging a clear warning and installing nothing over installing the wrong extension.
- Pin against the paths you actually verified. The current game version is **1.2.0.6**; the bundled loader is **6.3.0**.
- Keep the trees small: only the files whose vanilla targets differ belong in more than one tree. Unchanged extensions can stay shared.
- Extension paths are absolute `res://mods-unpacked/<id>/…` paths; build them with `plus_file`.
