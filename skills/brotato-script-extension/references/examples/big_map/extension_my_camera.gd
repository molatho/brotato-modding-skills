# Semantically equivalent reference script for
# Tinki-BigMapSolo2/extensions/my_camera.gd.
# Pattern: conditional branch on a config flag — either implement the
# behaviour yourself, or delegate to the vanilla method.
extends "res://global/my_camera.gd"

const MOD_ID := "MyName-BigMap"

var wide_camera_enabled := true
var zoom_intensity := 1.0


func _ready() -> void:
    if RunData.is_coop_run:
        return

    zoom_in_speed_factor = 1.0
    zoom_out_speed_factor = 1.0

    var mod_options = _get_mod_options()
    if mod_options == null:
        return

    var enabled = mod_options.get_value(MOD_ID, "wide_camera_enabled")
    if enabled != null:
        wide_camera_enabled = enabled
    var intensity = mod_options.get_value(MOD_ID, "zoom_intensity")
    if intensity != null:
        zoom_intensity = intensity

    mod_options.connect("config_changed", self, "_on_config_changed")


func _get_mod_options() -> Node:
    var mod_loader = get_tree().get_root().get_node_or_null("ModLoader")
    if mod_loader == null:
        return null
    for id in ["dami-ModOptions", "Oudstand-ModOptions"]:
        var mod_options_mod = mod_loader.get_node_or_null(id)
        if mod_options_mod:
            var mod_options = mod_options_mod.get_node_or_null("ModOptions")
            if mod_options:
                return mod_options
    return null


func _on_config_changed(mod_id: String, option_id: String, new_value) -> void:
    if mod_id != MOD_ID:
        return
    if option_id == "wide_camera_enabled":
        wide_camera_enabled = new_value
    elif option_id == "zoom_intensity":
        zoom_intensity = new_value


func _adjust_zoom(alive_targets: Array, delta: float) -> void:
    if wide_camera_enabled and not RunData.is_coop_run:
        var value = 1.0 + (zoom_intensity * (_max_zoom - 1.0))
        zoom = Vector2(value, value)
        return
    ._adjust_zoom(alive_targets, delta)
