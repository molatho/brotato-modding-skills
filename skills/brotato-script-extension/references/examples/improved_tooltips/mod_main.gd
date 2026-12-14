# Semantically equivalent reference script for
# _wl-ImprovedTooltips/mod_main.gd (version selection part).
# Pattern: detect the game build with CrashReporter.VERSION and install
# the matching extension tree (legacy/ beta/ current/).
extends Node

const MOD_ID := "MyName-ImprovedTooltips"


func _init() -> void:
    var dir = ModLoaderMod.get_unpacked_dir().plus_file(MOD_ID)
    var version = _game_version()
    for extension in _extensions_for(version):
        ModLoaderMod.install_script_extension("%s/extensions/%s/%s" % [dir, version, extension])


func _game_version() -> String:
    if CrashReporter == null:
        return "current"
    if CrashReporter.VERSION.begins_with("1.1.11"):
        return "legacy"
    if CrashReporter.VERSION.begins_with("1.2"):
        return "beta"
    return "current"


func _extensions_for(version: String) -> Array:
    match version:
        "legacy":
            return [
                "ui/menus/shop/item_popup.gd"
            ]
        "beta", "current":
            return [
                "ui/menus/shop/item_description.gd",
                "ui/menus/shop/item_popup.gd"
            ]
    return []
