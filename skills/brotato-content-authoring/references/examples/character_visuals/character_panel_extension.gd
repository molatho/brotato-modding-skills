# Semantically equivalent script extension for
# res://ui/menus/ingame/character_panel_ui.gd (vanilla 1.2.0.6), adapted for this
# reference. Install with ModLoaderMod.install_script_extension() from
# mod_main.gd::_init().
#
# The character-selection preview uses Character/Sprite (base potato texture) and
# overlays item_appearances. Replace the base texture for the custom character and
# restore the original whenever another character is selected.
extends "res://ui/menus/ingame/character_panel_ui.gd"

const CHARACTER_ID := "character_my_character"
const BODY_TEXTURE := "res://mods-unpacked/MyName-CoolThing/art/character_body.png"

var _preview_sprite: Sprite
var _default_preview_texture: Texture


func _ready() -> void:
    ._ready()
    _setup_preview_sprite()


func set_data(p_item_data: ItemParentData, _player_index: int) -> void:
    .set_data(p_item_data, _player_index)
    _setup_preview_sprite()
    if p_item_data != null and p_item_data.my_id == CHARACTER_ID:
        _preview_sprite.texture = load(BODY_TEXTURE)
    else:
        _preview_sprite.texture = _default_preview_texture


func _setup_preview_sprite() -> void:
    if _preview_sprite == null:
        var character_node = get_node("%Character")
        _preview_sprite = character_node.get_node("Sprite") as Sprite
        _default_preview_texture = _preview_sprite.texture
