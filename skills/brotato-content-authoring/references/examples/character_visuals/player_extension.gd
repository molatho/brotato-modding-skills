# Semantically equivalent script extension for res://entities/units/player/player.gd
# (vanilla 1.2.0.6), adapted for this reference. Install with
# ModLoaderMod.install_script_extension() from mod_main.gd::_init().
#
# The base potato body is the texture on Animation/Sprite. item_appearances only
# overlay eyes/hair/clothes. This replaces the body for one custom character and
# restores the default for every other character.
#
# Do NOT set the node's scale for a larger character: the AnimationPlayer animates
# Animation/Sprite:scale and Animation:scale, so runtime scale is overwritten.
# Upscale the texture asset itself instead (see references/character-visuals.md).
extends "res://entities/units/player/player.gd"

const CHARACTER_ID := "character_my_character"
const BODY_TEXTURE := "res://mods-unpacked/MyName-CoolThing/art/character_body.png"

var _body_sprite: Sprite
var _default_body_texture: Texture


func _ready() -> void:
    ._ready()
    _body_sprite = ($Animation/Sprite) as Sprite
    _default_body_texture = _body_sprite.texture
    _apply_character_body()


func apply_items_effects() -> void:
    .apply_items_effects()
    _apply_character_body()


func _apply_character_body() -> void:
    if _body_sprite == null:
        return
    if player_index >= 0 and RunData.players_data.size() > player_index:
        var character = RunData.get_player_character(player_index)
        if character != null and character.my_id == CHARACTER_ID:
            _body_sprite.texture = load(BODY_TEXTURE)
            return
    _body_sprite.texture = _default_body_texture
