# Semantically equivalent reference script for Tinki-BigMapSolo2/mod_main.gd.
# Pattern: a ModOptions client — deferred registration with a timer-based
# retry loop, option definitions, and value access helpers.
extends Node

const MOD_ID := "MyName-BigMap"
const MAX_RETRIES := 5

var options_registered := false


func _ready() -> void:
    call_deferred("_register_mod_options")


func _get_mod_options() -> Node:
    var root = get_tree().get_root()
    if root == null:
        return null
    var mod_loader = root.get_node_or_null("ModLoader")
    if mod_loader == null:
        return null
    for id in ["dami-ModOptions", "Oudstand-ModOptions"]:
        var mod_options_mod = mod_loader.get_node_or_null(id)
        if mod_options_mod:
            var mod_options = mod_options_mod.get_node_or_null("ModOptions")
            if mod_options:
                return mod_options
    return null


func _register_mod_options() -> void:
    if options_registered:
        return

    var mod_options = null
    var attempt := 0
    while attempt < MAX_RETRIES:
        mod_options = _get_mod_options()
        if mod_options:
            break
        attempt += 1
        if attempt < MAX_RETRIES:
            yield (get_tree().create_timer(0.2), "timeout")

    if mod_options == null:
        ModLoaderLog.error("Failed to register mod options", MOD_ID)
        return

    mod_options.register_mod_options(MOD_ID, {
        "tab_title": "Big Map",
        "options": [
            {
                "type": "toggle",
                "id": "wide_camera_enabled",
                "label": "Locked wide camera",
                "default": true
            },
            {
                "type": "slider",
                "id": "zoom_intensity",
                "label": "Wide view zoom level",
                "default": 1.0,
                "min": 0.0,
                "max": 1.0,
                "step": 0.05
            }
        ],
        "info_text": "Customize the camera behavior."
    })

    options_registered = true
    ModLoaderLog.info("Registered mod options", MOD_ID)


func get_setting(option_id: String):
    var mod_options = _get_mod_options()
    if mod_options == null:
        return null
    return mod_options.get_value(MOD_ID, option_id)


func set_setting(option_id: String, value) -> void:
    var mod_options = _get_mod_options()
    if mod_options == null:
        return
    mod_options.set_value(MOD_ID, option_id, value)
