# Semantically equivalent reference script for
# Coop-SharedLootBoxes/extensions/main.gd.
# Pattern: guard -> delegate -> extend on res://main.gd.
# The helper method names and private members come from vanilla main.gd.
extends "res://main.gd"

const MOD_ID := "MyName-SharedLootBoxes"

func on_consumable_picked_up(consumable: Node, player_index: int) -> void:
    if consumable.already_picked_up:
        .on_consumable_picked_up(consumable, player_index)
        return

    var consumable_data = consumable.consumable_data
    var player_count: int = RunData.get_player_count()

    var sizes_before := []
    for i in player_count:
        sizes_before.push_back(_consumables_to_process[i].size())

    .on_consumable_picked_up(consumable, player_index)

    if player_count < 2 or not _should_share(consumable_data):
        return

    var receiver_index := -1
    for i in player_count:
        if _consumables_to_process[i].size() > sizes_before[i]:
            receiver_index = i
            break

    if receiver_index == -1:
        return

    for i in player_count:
        if i != receiver_index:
            _give_box(consumable_data, i)


func _should_share(consumable_data) -> bool:
    if consumable_data == null or not consumable_data.to_be_processed_at_end_of_wave:
        return false

    var is_common = consumable_data.my_id_hash == Keys.consumable_item_box_hash
    var is_legendary = consumable_data.my_id_hash == Keys.consumable_legendary_item_box_hash
    if not is_common and not is_legendary:
        return false

    var config = ModLoaderConfig.get_current_config(MOD_ID)
    if config == null:
        return true

    if is_common:
        return config.data.get("SHARE_COMMON_BOX", true)
    return config.data.get("SHARE_LEGENDARY_BOX", true)


func _give_box(consumable_data, player_index: int) -> void:
    var entry = UpgradesUI.ConsumableToProcess.new()
    entry.consumable_data = consumable_data
    entry.player_index = player_index
    _consumables_to_process[player_index].push_back(entry)

    if player_index < _things_to_process_player_containers.size():
        _things_to_process_player_containers[player_index].consumables.add_element(consumable_data)

    RunData.get_player_effects(player_index)[Keys.crates_collected_hash] += 1
    LinkedStats.reset_player(player_index)
    ChallengeService.try_complete_challenge(
        ChallengeService.chal_crate_expectations_hash,
        RunData.get_player_effect(Keys.crates_collected_hash, player_index)
    )
