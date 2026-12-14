# Semantically equivalent reference script for the per-mod JSON IO used by
# _wl-ImprovedTooltips/mod_main.gd (the approach mentioned in config-api.md).
# Prefer ModLoaderConfig in new mods; this shows what that mod does internally:
# read a custom JSON file with _ModLoaderFile and wrap it in a ModConfig.
extends Node

const MOD_ID := "MyName-CoolThing"


func load_settings(save_path: String) -> ModConfig:
    var data: Dictionary = _ModLoaderFile.get_json_as_dict(save_path)
    var config := ModConfig.new(MOD_ID, data, save_path)

    if config.is_valid():
        return config

    # Fall back to the schema defaults and persist them.
    var default_config = ModLoaderConfig.get_default_config(MOD_ID)
    if default_config != null and default_config.is_valid:
        var fallback := ModConfig.new(MOD_ID, default_config.data, save_path)
        fallback.save_to_file()
        return fallback

    return null


func save_settings(config: ModConfig) -> void:
    if config == null or not config.is_valid():
        return
    config.save_to_file()
