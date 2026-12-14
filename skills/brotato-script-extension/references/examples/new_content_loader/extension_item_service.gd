# Semantically equivalent reference script for
# Yoko-NewContentLoader/extensions/item_service.gd.
# Pattern: pre/post wrap — call the vanilla method, then extend its result
# with content from the mod framework.
# The ncl_* helper methods and ProgressData.ncl_* API belong to the
# content framework this extension ships with.
extends "res://singletons/item_service.gd"


func get_stat(stat_hash: int) -> StatData:
    var stat: StatData = .get_stat(stat_hash)
    if stat != null:
        return stat
    for content in ProgressData.ncl_get_registered_contents():
        for content_stat in content.stats:
            if content_stat.stat_hash == stat_hash:
                return content_stat
    return null


func get_consumable_to_drop(unit: Unit, item_chance: float) -> ConsumableData:
    var consumable: ConsumableData = .get_consumable_to_drop(unit, item_chance)
    for content in ProgressData.ncl_get_registered_contents():
        consumable = content.ncl_update_consumable_to_get(consumable)
    return consumable


func init_unlocked_pool() -> void:
    .init_unlocked_pool()
    for tier_data in _tiers_data:
        for pool in [
            TierData.ALL_ITEMS,
            TierData.ITEMS,
            TierData.WEAPONS,
            TierData.CONSUMABLES,
            TierData.UPGRADES
        ]:
            tier_data[pool] = ncl_filter_active_content_resources(tier_data[pool])


func get_ordered_starting_weapons(starting_weapons: Array) -> Array:
    return ncl_filter_active_content_resources(.get_ordered_starting_weapons(starting_weapons))


func get_ordered_starting_items(starting_items: Array) -> Array:
    return ncl_filter_active_content_resources(.get_ordered_starting_items(starting_items))


func invalidate_items_cache() -> void:
    .invalidate_items_cache()
    _item_id_lookup = {}


func invalidate_weapons_cache() -> void:
    .invalidate_weapons_cache()
    _weapon_id_lookup = {}
    _base_weapon_lookup = {}


func ncl_filter_active_content_resources(resources: Array) -> Array:
    var active_resources: Array = []
    for resource in resources:
        if ProgressData.ncl_get_disabled_item_set(resource) == "":
            active_resources.append(resource)
    return active_resources
