# Semantically equivalent script extension for
# res://ui/menus/ingame/character_panel_ui.gd (vanilla 1.2.0.6), adapted for this
# reference. Install with ModLoaderMod.install_script_extension() from
# mod_main.gd::_init().
#
# The character-selection preview uses Character/Sprite (base potato texture) and
# overlays item_appearances; Character/Shadow uses the same silhouette. Replace the
# base body/shadow textures for the custom character and restore the originals
# whenever another character is selected.
# Do not call ._ready() from the _ready() override: the base _ready() still runs,
# and an explicit call runs it twice.
extends "res://ui/menus/ingame/character_panel_ui.gd"

const CHARACTER_ID := "character_my_character"
const BODY_TEXTURE := "res://mods-unpacked/MyName-CoolThing/art/character_body.png"
# The preview's Shadow also uses the body silhouette texture by default; swap it
# with the body (or point this at dedicated shadow art).
const SHADOW_TEXTURE := "res://mods-unpacked/MyName-CoolThing/art/character_body.png"

var _preview_sprite: Sprite
var _preview_shadow: Sprite
var _default_preview_texture: Texture
var _default_preview_shadow_texture: Texture


func _ready() -> void:
    _setup_preview_sprites()


func set_data(p_item_data: ItemParentData, _player_index: int) -> void:
    .set_data(p_item_data, _player_index)
    _setup_preview_sprites()
    if p_item_data != null and p_item_data.my_id == CHARACTER_ID:
        _preview_sprite.texture = load(BODY_TEXTURE)
        if _preview_shadow != null:
            _preview_shadow.texture = load(SHADOW_TEXTURE)
    else:
        _preview_sprite.texture = _default_preview_texture
        if _preview_shadow != null:
            _preview_shadow.texture = _default_preview_shadow_texture


func _setup_preview_sprites() -> void:
    if _preview_sprite == null:
        var character_node = get_node("%Character")
        _preview_sprite = character_node.get_node("Sprite") as Sprite
        _preview_shadow = character_node.get_node("Shadow") as Sprite
        _default_preview_texture = _preview_sprite.texture
        _default_preview_shadow_texture = _preview_shadow.texture
