# Content smoke test helper for a mod. Copy next to mod_main.gd, or adapt the
# checks into mod_main.gd. Adapted from the vanilla ItemService/ProgressData
# lookup + unlock APIs (the pattern reference mods use for lookup logging).
# The test launcher (scripts/launch_test.*) sets BROTATO_SMOKE_TEST=1 and
# BROTATO_SMOKE_TEST_OUT=<json path>; without those variables this node does nothing.
# With launch_test --mod <id>, BROTATO_SMOKE_TEST_MOD is also set and this helper
# does nothing when its mod_id does not match, so all-mods runs only check the
# target mod's helper. This only checks content registration/unlock state. For
# a live run with log scanning, use the separate playtest.gd helper.
#
# From mod_main.gd::_ready():
#   if OS.get_environment("BROTATO_SMOKE_TEST") == "1":
#       var smoke = preload("res://mods-unpacked/MyName-CoolThing/smoke_test.gd").new()
#       smoke.mod_id = MOD_ID
#       smoke.content_set_id = CONTENT_SET_ID
#       smoke.item_ids = ["item_my_thing"]
#       smoke.weapon_ids = ["weapon_my_weapon"]
#       smoke.character_ids = ["character_my_character"]
#       add_child(smoke)
extends Node

var mod_id := "MyName-CoolThing"
var content_set_id := ""
var item_ids := []
var weapon_ids := []
var character_ids := []
var require_unlocked := true
var wait_seconds := 0.75


func _ready() -> void:
    if OS.get_environment("BROTATO_SMOKE_TEST") != "1":
        queue_free()
        return
    var target_mod := OS.get_environment("BROTATO_SMOKE_TEST_MOD")
    if target_mod != "" and target_mod != mod_id:
        queue_free()
        return
    call_deferred("_run")


func _run() -> void:
    yield(get_tree().create_timer(wait_seconds), "timeout")

    var checks := {}
    var ok := true

    for item_id in item_ids:
        var item: ItemData = ItemService.get_element_safe(ItemService.get_items(), item_id)
        ok = _record(checks, ok, "item:" + item_id, item, "item")

    for weapon_id in weapon_ids:
        var weapon: WeaponData = null
        for candidate in ItemService.get_weapons():
            if candidate.weapon_id == weapon_id or candidate.my_id == weapon_id:
                weapon = candidate
                break
        ok = _record(checks, ok, "weapon:" + weapon_id, weapon, "weapon")

    for character_id in character_ids:
        var character: ItemData = ItemService.get_element_safe(ItemService.get_characters(), character_id)
        ok = _record(checks, ok, "character:" + character_id, character, "character")

    if content_set_id != "":
        var update_found := false
        for update in ItemService.update_data_list:
            if update != null and update.id == content_set_id:
                update_found = true
                break
        var active: bool = ProgressData.active_update_data.has(content_set_id)
        checks["content_set:" + content_set_id] = {"found": update_found, "active": active}
        ok = ok and update_found and active

    var result := {
        "mod_id": mod_id,
        "ok": ok,
        "checks": checks,
    }
    print("BROTATO_SMOKE_TEST ok=", ok, " result=", result)

    var out_path := OS.get_environment("BROTATO_SMOKE_TEST_OUT")
    if out_path != "":
        var file := File.new()
        var err := file.open(out_path, File.WRITE)
        if err == OK:
            file.store_string(JSON.print(result, "  ", true))
            file.close()
        else:
            print("BROTATO_SMOKE_TEST could not write ", out_path, " (error ", err, ")")

    get_tree().quit(0 if ok else 1)


func _record(checks: Dictionary, ok_so_far: bool, key: String, resource, kind: String) -> bool:
    var found: bool = resource != null
    var unlocked := false
    if found:
        if kind == "weapon":
            unlocked = ProgressData.weapons_unlocked.has(resource.weapon_id_hash)
        elif kind == "character":
            unlocked = ProgressData.characters_unlocked.has(resource.my_id_hash)
        else:
            unlocked = ProgressData.items_unlocked.has(resource.my_id_hash)
    checks[key] = {"found": found, "unlocked": unlocked}
    var passed: bool = found and (unlocked or not require_unlocked)
    return ok_so_far and passed
