# Gameplay playtest helper for a mod. Copy next to mod_main.gd and add the hook
# below. Adapted from the 1.2.0.6 start-run flow (reset RunData, add a character
# and starting kit, change to MenuData.game_scene) used by content mods.
# The test launcher (scripts/launch_test.*) sets BROTATO_PLAYTEST=1,
# BROTATO_PLAYTEST_OUT=<json>, and BROTATO_PLAYTEST_SECONDS=<seconds>; the
# helper starts a real run, lets it play for that many seconds, writes a JSON
# result, and quits. The launcher then scans the run's godot.log and
# modloader.log for errors.
#
# The real event loop matters here: content smoke checks prove resources exist,
# but only a live run exercises summons, clones, projectile effects, particle
# animations, and the rest of the runtime-only paths.
#
# From mod_main.gd::_ready():
#   if OS.get_environment("BROTATO_PLAYTEST") == "1":
#       var playtest = preload("res://mods-unpacked/MyName-CoolThing/playtest.gd").new()
#       playtest.mod_id = MOD_ID
#       playtest.character_id = "character_my_character"
#       playtest.weapon_ids = ["weapon_my_weapon"]
#       playtest.item_ids = ["item_my_thing"]
#       add_child(playtest)
#
# Optional environment overrides (also useful from CI):
#   BROTATO_PLAYTEST_CHARACTER, BROTATO_PLAYTEST_WEAPONS (comma-separated),
#   BROTATO_PLAYTEST_ITEMS (comma-separated), BROTATO_PLAYTEST_SECONDS.
# With launch_test --mod <id>, BROTATO_PLAYTEST_MOD is set and this helper does
# nothing when its mod_id does not match, so all-mods runs only start the
# target mod's playtest. The launcher also reads the target mod's
# .brotato-playtest.json and supplies the character/items/weapons/seconds.
extends Node

var mod_id := "MyName-CoolThing"
var character_id := "character_my_character"
var weapon_ids := []
var item_ids := []
var wait_seconds := 0.75
var run_seconds := 12
var _starting_inventory := {"items": {}, "weapons": {}}


func _ready() -> void:
    if OS.get_environment("BROTATO_PLAYTEST") != "1":
        queue_free()
        return

    var target_mod := OS.get_environment("BROTATO_PLAYTEST_MOD")
    if target_mod != "" and target_mod != mod_id:
        queue_free()
        return

    var env_character := OS.get_environment("BROTATO_PLAYTEST_CHARACTER")
    if env_character != "":
        character_id = env_character

    if OS.has_environment("BROTATO_PLAYTEST_WEAPONS"):
        weapon_ids = _split_csv(OS.get_environment("BROTATO_PLAYTEST_WEAPONS"))

    if OS.has_environment("BROTATO_PLAYTEST_ITEMS"):
        item_ids = _split_csv(OS.get_environment("BROTATO_PLAYTEST_ITEMS"))

    var env_seconds := OS.get_environment("BROTATO_PLAYTEST_SECONDS")
    if env_seconds != "":
        run_seconds = int(env_seconds)
    if run_seconds < 1:
        run_seconds = 1

    call_deferred("_run")


func _run() -> void:
    yield(get_tree().create_timer(wait_seconds), "timeout")

    var missing := {}
    var character = ItemService.get_element_safe(ItemService.get_characters(), character_id)
    if character == null:
        missing["character:" + character_id] = true

    var items := []
    for item_id in item_ids:
        var item = ItemService.get_element_safe(ItemService.get_items(), item_id)
        if item == null:
            missing["item:" + item_id] = true
        else:
            items.append(item)

    var weapons := []
    for weapon_id in weapon_ids:
        var weapon = _find_weapon(weapon_id)
        if weapon == null:
            missing["weapon:" + weapon_id] = true
        else:
            weapons.append(weapon)

    if not missing.empty():
        _finish(false, missing)
        return

    RunData.reset()
    RunData.current_zone = 0
    RunData.play_mode = RunData.PlayMode.SOLO
    RunData.add_character(character, 0)
    for starting_weapon in character.starting_weapons:
        RunData.add_weapon(starting_weapon, 0, true)
    RunData.add_starting_items_and_weapons()
    _starting_inventory = _count_inventory()
    for item in items:
        RunData.add_item(item, 0)
    for weapon in weapons:
        RunData.add_weapon(weapon, 0, true)

    ProgressData.load_status = LoadStatus.SAVE_OK
    ProgressData.increment_stat("run_started")
    ProgressData.save()

    print("BROTATO_PLAYTEST starting run character=", character_id, " seconds=", run_seconds,
        " starting_inventory=", _starting_inventory)
    var err = get_tree().change_scene(MenuData.game_scene)
    if err != OK:
        missing["scene:" + str(err)] = true
        _finish(false, missing)
        return

    yield(get_tree().create_timer(run_seconds), "timeout")
    print("BROTATO_PLAYTEST finished")
    _finish(true, {})
    get_tree().quit(0)


func _find_weapon(weapon_id: String):
    for candidate in ItemService.get_weapons():
        if candidate.weapon_id == weapon_id or candidate.my_id == weapon_id:
            return candidate
    return null


func _split_csv(value: String) -> Array:
    var out := []
    for part in value.split(",", false):
        var trimmed = part.strip_edges()
        if trimmed != "":
            out.append(trimmed)
    return out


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


func _finish(ok: bool, missing: Dictionary) -> void:
    var result := {
        "mode": "playtest",
        "mod_id": mod_id,
        "ok": ok,
        "character_id": character_id,
        "weapon_ids": weapon_ids,
        "item_ids": item_ids,
        "seconds": run_seconds,
        "missing": missing,
        "starting_inventory": _starting_inventory,
    }
    print("BROTATO_PLAYTEST ok=", ok, " result=", result)

    var out_path := OS.get_environment("BROTATO_PLAYTEST_OUT")
    if out_path != "":
        var file := File.new()
        var err := file.open(out_path, File.WRITE)
        if err == OK:
            file.store_string(JSON.print(result, "  ", true))
            file.close()
        else:
            print("BROTATO_PLAYTEST could not write ", out_path, " (error ", err, ")")

    if not ok:
        get_tree().quit(1)
