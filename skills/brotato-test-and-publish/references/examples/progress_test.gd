# Progression/unlock test helper for a mod. Copy next to mod_main.gd and add the
# hook shown below. Adapted from the 1.2.0.6 ChallengeService.complete_challenge,
# ProgressData unlock lists, and RunData.add_starting_items_and_weapons flow.
# The launcher (scripts/launch_test.* --progress) sets BROTATO_PROGRESS_TEST=1,
# BROTATO_PROGRESS_TEST_OUT=<json>, and (with --mod) BROTATO_PROGRESS_TEST_MOD.
# It completes the configured challenges with platform reporting disabled, verifies
# the configured/derived reward unlocks, and reports the run-start inventory.
#
# From mod_main.gd::_ready():
#   if OS.get_environment("BROTATO_PROGRESS_TEST") == "1":
#       var progress = preload("res://mods-unpacked/MyName-CoolThing/progress_test.gd").new()
#       progress.mod_id = MOD_ID
#       progress.character_id = "character_my_character"
#       add_child(progress)
#
# Optional environment overrides:
#   BROTATO_PROGRESS_TEST_CHARACTER
#   BROTATO_PROGRESS_TEST_CHALLENGES (comma-separated; empty derives chal_<character suffix>)
#   BROTATO_PROGRESS_TEST_EXPECTED_ITEMS (comma-separated; duplicates express counts)
#   BROTATO_PROGRESS_TEST_EXPECTED_WEAPONS (comma-separated; duplicates express counts)
# With launch_test --mod <id>, the launcher supplies recipe/character/challenge values.
extends Node

var mod_id := "MyName-CoolThing"
var character_id := "character_my_character"
var challenge_ids := []
var expected_starting_items := []
var expected_starting_weapons := []
var wait_seconds := 0.75

var _expect_items := false
var _expect_weapons := false
var _completed_events := []


func _ready() -> void:
    if OS.get_environment("BROTATO_PROGRESS_TEST") != "1":
        queue_free()
        return
    var target_mod := OS.get_environment("BROTATO_PROGRESS_TEST_MOD")
    if target_mod != "" and target_mod != mod_id:
        queue_free()
        return

    var env_character := OS.get_environment("BROTATO_PROGRESS_TEST_CHARACTER")
    if env_character != "":
        character_id = env_character
    if OS.has_environment("BROTATO_PROGRESS_TEST_CHALLENGES"):
        challenge_ids = _split_csv(OS.get_environment("BROTATO_PROGRESS_TEST_CHALLENGES"))
    if OS.has_environment("BROTATO_PROGRESS_TEST_EXPECTED_ITEMS"):
        _expect_items = true
        var expected_item_value := OS.get_environment("BROTATO_PROGRESS_TEST_EXPECTED_ITEMS")
        if expected_item_value == "__BROTATO_EMPTY__":
            expected_item_value = ""
        expected_starting_items = _split_csv(expected_item_value)
    if OS.has_environment("BROTATO_PROGRESS_TEST_EXPECTED_WEAPONS"):
        _expect_weapons = true
        var expected_weapon_value := OS.get_environment("BROTATO_PROGRESS_TEST_EXPECTED_WEAPONS")
        if expected_weapon_value == "__BROTATO_EMPTY__":
            expected_weapon_value = ""
        expected_starting_weapons = _split_csv(expected_weapon_value)
    if challenge_ids.empty():
        challenge_ids = [_default_challenge_for(character_id)]
    call_deferred("_run")


func _run() -> void:
    yield(get_tree().create_timer(wait_seconds), "timeout")

    var ok := true
    var missing := {}
    var challenge_results := []
    var character = ItemService.get_element_safe(ItemService.get_characters(), character_id)
    if character == null:
        missing["character:" + character_id] = true
        ok = false

    if not ChallengeService.is_connected("challenge_completed", self, "_on_challenge_completed"):
        ChallengeService.connect("challenge_completed", self, "_on_challenge_completed")
    _completed_events = []

    var evaluated := {}
    for challenge_id in challenge_ids:
        if evaluated.has(challenge_id):
            continue
        evaluated[challenge_id] = true
        var challenge_hash := Keys.generate_hash(challenge_id)
        var chal: ChallengeData = ChallengeService.get_chal(challenge_hash)
        var entry := {
            "id": challenge_id,
            "requested": true,
            "found": chal != null,
        }
        if chal == null:
            missing["challenge:" + challenge_id] = true
            ok = false
            challenge_results.append(entry)
            continue

        var already_completed = ChallengeService.is_challenge_completed(challenge_hash)
        entry["already_completed"] = already_completed
        entry["completed_before"] = already_completed
        if already_completed:
            ok = false
        ChallengeService.complete_challenge(challenge_hash, false)
        entry["completed"] = ChallengeService.is_challenge_completed(challenge_hash)
        if not entry["completed"]:
            ok = false
        entry["reward"] = _reward_info(chal)
        if entry["reward"]["checked"] and not entry["reward"]["unlocked"]:
            ok = false
        challenge_results.append(entry)

    # complete_challenge can cascade to other challenges (for example, the
    # Droid/Variant -> Flesh and Steel chain). Record and verify those too.
    for chal in _completed_events:
        if chal == null or evaluated.has(chal.my_id):
            continue
        evaluated[chal.my_id] = true
        var entry := {
            "id": chal.my_id,
            "requested": false,
            "found": true,
            "already_completed": false,
            "completed_before": false,
            "completed": ChallengeService.is_challenge_completed(chal.my_id_hash),
            "reward": _reward_info(chal),
        }
        if not entry["completed"]:
            ok = false
        if entry["reward"]["checked"] and not entry["reward"]["unlocked"]:
            ok = false
        challenge_results.append(entry)

    var actual_inventory := {"items": {}, "weapons": {}}
    var inventory_check := {
        "checked_items": _expect_items,
        "checked_weapons": _expect_weapons,
        "ok": true,
        "missing_items": {},
        "extra_items": {},
        "missing_weapons": {},
        "extra_weapons": {},
    }
    if character != null:
        RunData.reset()
        RunData.current_zone = 0
        RunData.play_mode = RunData.PlayMode.SOLO
        RunData.add_character(character, 0)
        RunData.add_starting_items_and_weapons()
        actual_inventory = _count_inventory()
        if _expect_items:
            _compare_inventory(actual_inventory["items"], _count_ids(expected_starting_items),
                inventory_check["missing_items"], inventory_check["extra_items"], inventory_check)
        if _expect_weapons:
            _compare_inventory(actual_inventory["weapons"], _count_ids(expected_starting_weapons),
                inventory_check["missing_weapons"], inventory_check["extra_weapons"], inventory_check)
    else:
        inventory_check["ok"] = false

    if not inventory_check["ok"]:
        ok = false

    _finish(ok, character_id, challenge_ids, challenge_results, missing, actual_inventory,
        expected_starting_items, expected_starting_weapons, inventory_check)


func _default_challenge_for(value: String) -> String:
    var suffix := value
    var prefix := "character_"
    if suffix.begins_with(prefix):
        suffix = suffix.substr(prefix.length())
    return "chal_" + suffix


func _split_csv(value: String) -> Array:
    var out := []
    for part in value.split(",", false):
        var trimmed = part.strip_edges()
        if trimmed != "":
            out.append(trimmed)
    return out


func _on_challenge_completed(chal_data) -> void:
    if chal_data is ChallengeData:
        _completed_events.append(chal_data)


func _reward_info(chal: ChallengeData) -> Dictionary:
    var info := {
        "type": chal.get_reward_type_string(),
        "has_reward": chal.reward != null,
        "id": "",
        "checked": false,
        "unlocked": true,
    }
    if chal.reward == null:
        return info
    if chal.reward_type == ChallengeData.RewardType.DIFFICULTY:
        return info

    var unlock_list: Array = []
    var id_property := "my_id"
    match chal.reward_type:
        ChallengeData.RewardType.ITEM:
            unlock_list = ProgressData.items_unlocked
        ChallengeData.RewardType.WEAPON:
            unlock_list = ProgressData.weapons_unlocked
            id_property = "weapon_id"
        ChallengeData.RewardType.ZONE:
            unlock_list = ProgressData.zones_unlocked
        ChallengeData.RewardType.STARTING_WEAPON:
            unlock_list = ProgressData.weapons_unlocked
            id_property = "weapon_id"
        ChallengeData.RewardType.CONSUMABLE:
            unlock_list = ProgressData.consumables_unlocked
        ChallengeData.RewardType.UPGRADE:
            unlock_list = ProgressData.upgrades_unlocked
            id_property = "upgrade_id"
        ChallengeData.RewardType.CHARACTER:
            unlock_list = ProgressData.characters_unlocked
        ChallengeData.RewardType.SYSTEM:
            unlock_list = ProgressData.systems_unlocked
        _:
            return info

    var reward_id := str(chal.reward.get(id_property))
    info["id"] = reward_id
    info["checked"] = true
    info["unlocked"] = unlock_list.has(Keys.generate_hash(reward_id))
    return info


func _count_inventory() -> Dictionary:
    var items := {}
    var weapons := {}
    var player_data = RunData.players_data[0]
    for item in player_data.items:
        if item == null or item is CharacterData:
            continue
        var item_id := str(item.my_id)
        items[item_id] = int(items.get(item_id, 0)) + 1
    for weapon in player_data.weapons:
        if weapon == null:
            continue
        var weapon_id := str(weapon.weapon_id)
        if weapon_id == "":
            weapon_id = str(weapon.my_id)
        weapons[weapon_id] = int(weapons.get(weapon_id, 0)) + 1
    return {"items": items, "weapons": weapons}


func _count_ids(ids: Array) -> Dictionary:
    var counts := {}
    for id in ids:
        var key := str(id)
        counts[key] = int(counts.get(key, 0)) + 1
    return counts


func _compare_inventory(actual: Dictionary, expected: Dictionary, missing: Dictionary,
        extra: Dictionary, check: Dictionary) -> void:
    for id in expected:
        var want := int(expected[id])
        var have := int(actual.get(id, 0))
        if have < want:
            missing[id] = want - have
    for id in actual:
        var want := int(expected.get(id, 0))
        var have := int(actual[id])
        if have > want:
            extra[id] = have - want
    if not missing.empty() or not extra.empty():
        check["ok"] = false


func _finish(ok: bool, character: String, ids: Array, challenge_results: Array,
        missing: Dictionary, inventory: Dictionary, expected_items: Array,
        expected_weapons: Array, inventory_check: Dictionary) -> void:
    var result := {
        "mode": "progress",
        "mod_id": mod_id,
        "ok": ok,
        "character_id": character,
        "challenge_ids": ids,
        "challenges": challenge_results,
        "missing": missing,
        "starting_inventory": inventory,
        "expected_starting_items": expected_items,
        "expected_starting_weapons": expected_weapons,
        "inventory_check": inventory_check,
    }
    print("BROTATO_PROGRESS ok=", ok, " result=", result)

    var out_path := OS.get_environment("BROTATO_PROGRESS_TEST_OUT")
    if out_path != "":
        var file := File.new()
        var err := file.open(out_path, File.WRITE)
        if err == OK:
            file.store_string(JSON.print(result, "  ", true))
            file.close()
        else:
            print("BROTATO_PROGRESS could not write ", out_path, " (error ", err, ")")
    get_tree().quit(0 if ok else 1)
