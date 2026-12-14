# Semantically equivalent reference implementation of a content-pack
# registration, modelled on Yoko-NewContentLoader/NewContent.gd
# (add_resources / remove_resources). Simplified: shows the set-based
# registration sequence without the framework's dependency tracking and
# extra content categories. Items/weapons/characters go through ItemSetData,
# NOT ItemService.items/weapons/characters (1.2.0.6 rebuilds those lists).
extends Resource

export(String) var my_id = ""
export(String) var content_name = ""
export(Texture) var content_icon
export(Texture) var content_logo

export(Array, Resource) var items = []
export(Array, Resource) var weapons = []
export(Array, Resource) var characters = []
export(Array, Resource) var stats = []
export(Array, Resource) var effects = []
export(Array, Resource) var entities = []
export(Array, Resource) var zones = []
export(Array, Resource) var bosses = []
export(Array, Translation) var translations = []

var _registered := false
var _update_data: UpdateData


func add_resources() -> void:
    if _registered:
        return
    _registered = true

    for translation in translations:
        TranslationServer.add_translation(translation)

    # Hash everything the item set will reference, and link weapon tier chains.
    for resource in items + weapons + characters + stats:
        if resource.has_method("_generate_hashes"):
            resource._generate_hashes()
    for weapon in weapons:
        if weapon.upgrades_into != null:
            weapon.upgrades_into.previous_upgrade = weapon

    # Non-item-set categories still live in their ItemService/ZoneService arrays.
    _append(ItemService.stats, stats)
    _append(ItemService.effects, effects)
    _append(ItemService.entities, entities)
    _append(ZoneService.zones, zones)
    _append(ZoneService.bosses, bosses)

    for stat in ItemService.stats:
        stat.generate_hashes()
    Utils.reset_stat_keys()

    _register_content_set()
    ItemService.invalidate_items_cache()
    ItemService.invalidate_weapons_cache()
    ItemService.invalidate_characters_cache()
    ProgressData.refresh_active_update_data()
    ProgressData.add_unlocked_by_default()
    ItemService.init_unlocked_pool()


func remove_resources() -> void:
    if not _registered:
        return
    _registered = false

    for translation in translations:
        TranslationServer.remove_translation(translation)

    _remove(ItemService.stats, stats)
    _remove(ItemService.effects, effects)
    _remove(ItemService.entities, entities)
    _remove(ZoneService.zones, zones)
    _remove(ZoneService.bosses, bosses)

    if _update_data != null:
        ItemService.update_data_list.erase(_update_data)
        _update_data = null

    Utils.reset_stat_keys()
    ItemService.invalidate_items_cache()
    ItemService.invalidate_weapons_cache()
    ItemService.invalidate_characters_cache()
    ProgressData.refresh_active_update_data()
    ItemService.init_unlocked_pool()


func _append(target: Array, source: Array) -> void:
    for resource in source:
        if resource.has_method("_generate_hashes"):
            resource._generate_hashes()
        target.append(resource)


func _remove(target: Array, source: Array) -> void:
    for resource in source:
        target.erase(resource)


func _register_content_set() -> void:
    var item_set := ItemSetData.new()
    item_set.my_id = my_id
    item_set._generate_hashes()
    item_set.items = items.duplicate()
    item_set.weapons = weapons.duplicate()
    item_set.characters = characters.duplicate()
    item_set.stats = stats.duplicate()

    _update_data = UpdateData.new()
    _update_data.id = my_id
    _update_data.name = content_name if content_name != "" else my_id
    _update_data.update_type = UpdateData.UpdateType.UPDATE
    _update_data.item_set = item_set
    _update_data.icon = content_icon
    _update_data.baner_logo = content_logo if content_logo != null else content_icon
    _update_data.color = Color.white
    ItemService.update_data_list.append(_update_data)
