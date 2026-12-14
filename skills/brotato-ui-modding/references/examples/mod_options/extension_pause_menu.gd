# Semantically equivalent reference script for
# dami-ModOptions/extensions/ui/menus/ingame/pause_menu.gd.
# Pattern: add a tab to the pause menu — duplicate a vanilla button,
# append the page to tab_container, register in both tab arrays.
extends "res://ui/menus/ingame/pause_menu.gd"

const TAB_SCENE := "res://mods-unpacked/MyName-CoolThing/ui/my_tab.tscn"


func _ready() -> void:
    var button_container = _menu_options.get_node_or_null("Buttons/HBoxContainer2")
    var button_controller = _menu_options.get_node_or_null("Buttons")
    if button_container == null or button_controller == null:
        ModLoaderLog.warning("pause menu layout changed", "CoolThing")
        return

    var last_button_index = button_container.get_child_count() - 2
    var last_button = button_container.get_child(last_button_index)
    var tab_button = last_button.duplicate()
    tab_button.name = "ButtonMyTab"
    button_container.add_child_below_node(last_button, tab_button)
    tab_button.connect("pressed", button_controller, "_change_tab", [last_button_index])
    tab_button.text = "My Mod"

    button_controller.buttons_tab_np.push_back(tab_button.get_path())
    button_controller.tab_container.add_child(load(TAB_SCENE).instance())
    button_controller.buttons_tab.push_back(tab_button)
