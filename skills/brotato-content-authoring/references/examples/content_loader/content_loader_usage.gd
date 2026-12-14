# Semantically equivalent usage example for Darkly77-ContentLoader
# (https://github.com/BrotatoMods/Brotato-ContentLoader), adapted from its README.
# Dependency setup: fetch Darkly77-ContentLoader AND Darkly77-Brotils with the
# workspace skill's `deps add`, and declare Darkly77-ContentLoader in manifest.json.
extends Node

const MOD_ID := "MyName-CoolThing"


func _ready() -> void:
    # ContentLoader is a node under the ModLoader autoload, named after its mod id.
    var content_loader = get_node_or_null("/root/ModLoader/Darkly77-ContentLoader/ContentLoader")
    if content_loader == null:
        ModLoaderLog.error("Darkly77-ContentLoader is not loaded; add it as a dependency", MOD_ID)
        return

    var content_dir := "res://mods-unpacked/%s/content_data/" % MOD_ID

    # Each .tres is a ContentData resource from the dependency, with arrays such as:
    # items, weapons, characters, sets, challenges, upgrades, consumables, elites,
    # difficulties, debug_items, debug_weapons.
    content_loader.load_data(content_dir + "items.tres", MOD_ID)
    content_loader.load_data(content_dir + "weapons.tres", MOD_ID)
