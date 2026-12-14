# Semantically equivalent (simplified) reference script for
# _wl-ImprovedTooltips/current/extensions/ui/menus/shop/item_description.gd.
# Pattern: restyle an existing tooltip by extending its vanilla script,
# calling the vanilla implementation, then changing the label's state.
extends "res://ui/menus/shop/item_description.gd"

const WANTED_TAG_ICON := preload("res://items/global/info.png")


func set_item(item_data: ItemParentData, player_index: int, item_count := 1):
    .set_item(item_data, player_index, item_count)

    # Add a marker for items that match the character's wanted tags.
    if item_data is ItemData:
        _category.expand_icon = false
        _category.icon = null
        var wanted := false
        var character = RunData.get_player_character(player_index)
        if character != null:
            for tag in item_data.tags:
                if character.wanted_tags.has(tag):
                    wanted = true
                    break
        if wanted:
            _category.expand_icon = true
            _category.icon = WANTED_TAG_ICON

    # Rewrite the weapon stats label with values computed for the current build.
    if item_data is WeaponData and get_weapon_stats().visible:
        var text: String = get_weapon_stats().bbcode_text
        var stats: WeaponStats = item_data.stats
        var args := WeaponServiceInitStatsArgs.new()
        args.sets = item_data.sets
        args.effects = item_data.effects
        var live
        if item_data.type == WeaponData.Type.MELEE:
            live = WeaponService.init_melee_stats(stats, player_index, args)
        else:
            live = WeaponService.init_ranged_stats(stats, player_index, false, args)
        text = text.replace(str(live.damage), Text.get_formatted_number(live.damage))
        get_weapon_stats().bbcode_text = text
