# Godot 3.6 vs Godot 4 — what to write instead

Brotato is **Godot 3.6.1** (`Godot Engine v3.6.1.stable.custom_build`). Godot 4 syntax will fail to parse and the mod will silently not run. The decompiled vanilla code uses Godot 3 syntax with typed GDScript.

## Syntax mapping

| If you are about to write (Godot 4) | Write this instead (Godot 3.6) |
|---|---|
| `@export var speed: int = 10` | `export(int) var speed = 10` |
| `@export_range(0, 10) var speed` | `export(int, 0, 10) var speed` |
| `@onready var label = $Label` | `onready var label = $Label` |
| `@tool` | `tool` (first line) |
| `super.method()` | `.method()` |
| `sig.connect(obj.method)` | `connect("sig", obj, "method")` |
| `await get_tree().create_timer(1.0).timeout` | `yield(get_tree().create_timer(1.0), "timeout")` |
| `var arr: Array[int] = []` | `var arr = []` (no typed arrays in 3.x) |
| `PackedStringArray` | `PoolStringArray` |
| `FileAccess.open(path, FileAccess.READ)` | `File.new().open(path, File.READ)` |
| `DirAccess.open(path)` | `Directory.new().open(path)` |
| `path.path_join("x")` | `path.plus_file("x")` |
| `load(path).instantiate()` | `load(path).instance()` |
| `Callable` / `func() -> void:` lambdas | `Funcref` / no lambdas |
| `StringName` / `&"name"` | plain `String` |
| `Node3D`, `Spatial` | `Spatial` (2D game — rarely relevant) |
| `randf_range(a, b)` | `rand_range(a, b)` |
| `get_tree().change_scene_to_file(p)` | `get_tree().change_scene(p)` |

## Still valid in 3.6 (safe to use)

- Typed GDScript: `func f(x: int) -> void:`, `var n: int = 0`, `:=` inference, `class_name X`, `extends "res://…"`.
- `export(Array, Resource) var things`, `export(Dictionary)`, `export(String, DIR)`.
- `setget` property syntax: `var x setget set_x, get_x`.
- `signal name(arg)` and `emit_signal("name", arg)`.
- `preload` / `load` with `res://` paths.
- `is_instance_valid()`, `is`, `as`, `str()`, `int()`, `range()`.
- `get_node_or_null("Path")`, `find_node(...)`, `add_child(...)`.
- `OS.get_name()`, `OS.has_feature("editor")`, `OS.get_executable_path()`.
- `ProjectSettings.globalize_path(...)`, `ProjectSettings.load_resource_pack(path, replace)`.

## Modding-specific idioms

- Join paths with `plus_file()`, not string concatenation: `dir.plus_file("manifest.json")`. `ModLoaderMod.get_unpacked_dir()` already ends in `/`.
- Listen to mod options with the 3-arg `connect("config_changed", self, "_on_config_changed")` (BigMap) or `connect("config_changed", self, "_on_config_changed")`; the signal handler takes `(mod_id, option_id, new_value)`.
- `yield` inside `mod_main.gd::_init()` is a bug — the loader does not await mod init. Put deferred work in `_ready()`.
- `get_tree().create_timer(...)` returns `SceneTreeTimer` in 3.6; `yield(timer, "timeout")` is the correct await.

## Signals / callbacks cheat-sheet

```gdscript
# connect
some_node.connect("pressed", self, "_on_pressed")
# disconnect
some_node.disconnect("pressed", self, "_on_pressed")
# signal declaration
signal my_signal(value)
# emit
emit_signal("my_signal", 42)
# yield to timer
yield(get_tree().create_timer(0.2), "timeout")
```

## Decompiled code is not idiomatic

GDRE output may show `var x: = 5` and stripped comments. Write `var x := 5`; never copy the spacing artefact.
