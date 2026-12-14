# Semantically equivalent primary (no-framework) content registration example for
# Brotato 1.2.0.6, adapted from ItemService._rebuild_* and NCL's
# NewContent.gd::_ncl_register_item_set / ProgressData.add_unlocked_by_default flow.
# Register an ItemSetData wrapped in an UpdateData after the autoloads exist;
# never append directly to ItemService.items/weapons/characters in 1.2.0.6.
extends Node

const MOD_ID := "MyName-CoolThing"
const CONTENT_SET_ID := "coolthing_content"
const LOG_NAME := "CoolThing:Content"


func _ready() -> void:
    call_deferred("_register_content")


func _register_content() -> void:
    # Avoid registering twice (e.g. after a scene reload).
    for existing in ItemService.update_data_list:
        if existing != null and existing.id == CONTENT_SET_ID:
            return

    var base := ModLoaderMod.get_unpacked_dir().plus_file(MOD_ID).plus_file("content")
    var item: ItemData = load(base.plus_file("items/my_thing_data.tres"))
    var weapon_t1: WeaponData = load(base.plus_file("weapons/my_weapon/1/my_weapon_data.tres"))
    var weapon_t2: WeaponData = load(base.plus_file("weapons/my_weapon/2/my_weapon_data.tres"))

    item._generate_hashes()
    weapon_t1._generate_hashes()
    weapon_t2._generate_hashes()
    weapon_t1.upgrades_into = weapon_t2       # link the tier chain yourself;
    weapon_t2.previous_upgrade = weapon_t1    # ItemService only links base content in _ready()

    var item_set := ItemSetData.new()
    item_set.my_id = CONTENT_SET_ID
    item_set._generate_hashes()
    item_set.items = [item]
    item_set.weapons = [weapon_t1, weapon_t2]
    # item_set.characters = [character]        # CharacterData, hashed the same way

    var update := UpdateData.new()
    update.id = CONTENT_SET_ID
    update.name = "My content set"
    update.update_type = UpdateData.UpdateType.UPDATE
    update.item_set = item_set
    # Optional display fields used by the content-set selector:
    # update.icon = ...
    # update.baner_logo = ...
    # update.color = Color.white

    for stat in ItemService.stats:
        stat.generate_hashes()
    Utils.reset_stat_keys()

    ItemService.update_data_list.append(update)
    ItemService.invalidate_items_cache()
    ItemService.invalidate_weapons_cache()
    ItemService.invalidate_characters_cache()
    ProgressData.refresh_active_update_data()
    ProgressData.add_unlocked_by_default()
    ItemService.init_unlocked_pool()

    ModLoaderLog.info("Registered content set " + CONTENT_SET_ID, LOG_NAME)
