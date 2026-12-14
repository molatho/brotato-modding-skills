# Semantically equivalent reference script for a custom Effect subclass,
# modelled on the vanilla effects/items/gain_stat_for_every_stat_effect.gd.
# Pattern: extend res://items/global/effect.gd, export extra fields, register
# a stable id, implement apply/unapply for run state and get_args for tooltips.
tool
class_name ExampleGainStatPerScaledStatEffect
extends "res://items/global/effect.gd"

export(int) var nb_stat_scaled = 1
export(String) var stat_scaled = ""
export(bool) var perm_stats_only = true

var stat_scaled_hash: int = Keys.empty_hash


func _generate_hashes() -> void:
    ._generate_hashes()
    stat_scaled_hash = Keys.generate_hash(stat_scaled)


static func get_id() -> String:
    return "example_gain_stat_per_scaled_stat"


func apply(player_index: int) -> void:
    var effects = RunData.get_player_effects(player_index)
    effects[Keys.stat_links_hash].push_back([
        key_hash, value, stat_scaled_hash, nb_stat_scaled, perm_stats_only
    ])


func unapply(player_index: int) -> void:
    var effects = RunData.get_player_effects(player_index)
    effects[Keys.stat_links_hash].erase([
        key_hash, value, stat_scaled_hash, nb_stat_scaled, perm_stats_only
    ])


func get_args(player_index: int) -> Array:
    var bonus = RunData.get_scaling_bonus(
        value, stat_scaled, nb_stat_scaled, perm_stats_only, player_index
    )
    return [
        str(value),
        tr(key.to_upper()),
        str(nb_stat_scaled),
        tr(stat_scaled.to_upper()),
        str(bonus)
    ]


func get_args_tool() -> Array:
    return [
        str(value),
        tr(key.to_upper()),
        str(nb_stat_scaled),
        tr(stat_scaled.to_upper()),
        "0"
    ]


func serialize() -> Dictionary:
    var serialized = .serialize()
    serialized.stat_scaled = stat_scaled
    serialized.nb_stat_scaled = nb_stat_scaled
    serialized.perm_stats_only = perm_stats_only
    return serialized


func deserialize_and_merge(serialized: Dictionary) -> void:
    .deserialize_and_merge(serialized)
    if serialized.has("stat_scaled"):
        stat_scaled = serialized.stat_scaled
    if serialized.has("nb_stat_scaled"):
        nb_stat_scaled = serialized.nb_stat_scaled
    if serialized.has("perm_stats_only"):
        perm_stats_only = serialized.perm_stats_only
